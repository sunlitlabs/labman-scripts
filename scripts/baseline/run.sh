#!/bin/sh
# Baseline host setup for Debian and Ubuntu (Proxmox included). Safe to run again: every step checks first.
# LABMAN_DRY_RUN=1 changes nothing: it reports where the machine stands and what a real run would change.

dry="${LABMAN_DRY_RUN:-0}"
reboot="${REBOOT:-0}"
fail2ban="${ENABLE_FAIL2BAN:-1}"
ignoreip="${IGNORE_IP:-127.0.0.1/8 ::1 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16}"
max_tries="${SSH_MAX_AUTH_TRIES:-3}"
auto_reboot="${AUTO_REBOOT:-1}"
reboot_time="${AUTO_REBOOT_TIME:-04:00}"

if [ ! -f /etc/debian_version ]; then
    echo "This script supports Debian-family machines only." >&2
    exit 2
fi
export DEBIAN_FRONTEND=noninteractive

is_pve=0
command -v pveversion >/dev/null 2>&1 && is_pve=1
is_kvm=0
[ "$(systemd-detect-virt 2>/dev/null || true)" = kvm ] && is_kvm=1

[ "$dry" = "1" ] && echo "DRY RUN: nothing is changed." && echo
echo "machine: $(. /etc/os-release && echo "$PRETTY_NAME")$([ "$is_pve" = 1 ] && echo ', Proxmox VE')"

# put FILE MODE < content: write the file when its content differs. Returns 0 when it changed (or would), 1 when not.
put() {
    tmp=$(mktemp)
    cat > "$tmp"
    if [ -f "$1" ] && cmp -s "$tmp" "$1"; then
        rm -f "$tmp"
        return 1
    fi
    if [ "$dry" = "1" ]; then
        echo "would write $1"
    else
        install -m "$2" -o root -g root "$tmp" "$1"
        echo "+ wrote $1"
    fi
    rm -f "$tmp"
    return 0
}

# ---- audit

echo
echo "== where it stands"
apt-get update -qq 2>/dev/null || echo "(apt update failed: the numbers below may be out of date)"
upgradable=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst' || true)
echo "upgradable packages: $upgradable"
if [ -f /var/run/reboot-required ]; then echo "reboot required: yes"; else echo "reboot required: no"; fi
if command -v sshd >/dev/null 2>&1; then
    echo "effective sshd settings:"
    sshd -T 2>/dev/null | grep -E '^(passwordauthentication|pubkeyauthentication|permitrootlogin|maxauthtries|usepam) ' | sed 's/^/  /' || true
fi
for svc in fail2ban prometheus-node-exporter; do
    state=$(systemctl is-active "$svc" 2>/dev/null || true)
    echo "$svc: ${state:-not installed}"
done

# ---- packages

echo
echo "== packages"
packages="curl wget vim htop jq rsync unzip zip git tmux net-tools python3-pip python3-venv python3-apt python3-setuptools software-properties-common apt-transport-https needrestart apparmor apparmor-utils unattended-upgrades apt-listchanges prometheus-node-exporter"
[ "$fail2ban" = "1" ] && packages="$packages fail2ban"
[ "$is_kvm" = "1" ] && packages="$packages qemu-guest-agent"

missing=""
for p in $packages; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || missing="$missing $p"
done

# A package that does not exist on this release is skipped (and said so), not allowed to stop the whole setup.
installable=""
unavailable=""
for p in $missing; do
    if apt-cache policy "$p" 2>/dev/null | grep -q 'Candidate: [^(]'; then installable="$installable $p"; else unavailable="$unavailable $p"; fi
done
[ -n "$unavailable" ] && echo "not available on this release, skipped:$unavailable"

if [ "$dry" = "1" ]; then
    echo "would install the $upgradable available update(s) (safe upgrade: nothing is removed)"
    echo "would install:${installable:- nothing, all baseline packages are present}"
else
    apt-get -y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold upgrade
    # shellcheck disable=SC2086
    [ -z "$installable" ] || apt-get -y -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold install $installable
    apt-get -y autoremove
    apt-get -y autoclean
    echo "+ packages are up to date"
fi

# ---- unattended upgrades

echo
echo "== unattended upgrades"
put /etc/apt/apt.conf.d/20auto-upgrades 0644 <<'EOF' || true
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
if [ "$is_pve" = "1" ] || [ "$auto_reboot" != "1" ]; then reboot_flag=false; else reboot_flag=true; fi
put /etc/apt/apt.conf.d/52labman-unattended-upgrades 0644 <<EOF || true
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "$reboot_flag";
Unattended-Upgrade::Automatic-Reboot-Time "$reboot_time";
EOF
echo "automatic reboot after updates: $reboot_flag$([ "$reboot_flag" = true ] && echo " at $reboot_time")"

# ---- ssh

echo
echo "== ssh hardening"
cfg=/etc/ssh/sshd_config
if [ -f "$cfg" ]; then
    root_login=no
    [ "$is_pve" = "1" ] && root_login=prohibit-password
    tmp=$(mktemp)
    cp "$cfg" "$tmp"
    for pair in "PasswordAuthentication no" "ChallengeResponseAuthentication no" "PubkeyAuthentication yes" "PermitRootLogin $root_login" "UsePAM yes" "MaxAuthTries $max_tries"; do
        key=${pair%% *}
        if grep -Eq "^#?[[:space:]]*${key}[[:space:]]+" "$tmp"; then
            sed -i -E "s|^#?[[:space:]]*${key}[[:space:]]+.*|$pair|" "$tmp"
        else
            echo "$pair" >> "$tmp"
        fi
    done
    if cmp -s "$tmp" "$cfg"; then
        echo "sshd_config already has the baseline settings"
    elif [ "$dry" = "1" ]; then
        echo "would change sshd_config:"
        diff "$cfg" "$tmp" | grep '^[<>]' | sed 's/^/  /' || true
    else
        sshd_bin=$(command -v sshd || echo /usr/sbin/sshd)
        if "$sshd_bin" -t -f "$tmp"; then
            cp -p "$cfg" "$cfg.bak.$(date +%Y%m%d%H%M%S)"
            install -m 0600 -o root -g root "$tmp" "$cfg"
            systemctl restart ssh 2>/dev/null || systemctl restart sshd
            echo "+ sshd_config updated and ssh restarted (the current connection stays open)"
        else
            echo "! the new sshd_config does not validate: left as it was" >&2
            rm -f "$tmp"
            exit 1
        fi
    fi
    rm -f "$tmp"
    # A file in sshd_config.d that is read first can still override these: say so instead of staying silent.
    if [ "$dry" != "1" ] && command -v sshd >/dev/null 2>&1; then
        if sshd -T 2>/dev/null | grep -q '^passwordauthentication yes'; then
            echo "! sshd still allows password logins: a file in /etc/ssh/sshd_config.d overrides sshd_config" >&2
        fi
    fi
else
    echo "no $cfg: skipped"
fi

# ---- fail2ban

echo
echo "== fail2ban"
if [ "$fail2ban" = "1" ]; then
    changed=0
    if [ "$dry" = "1" ] && [ ! -d /etc/fail2ban/jail.d ]; then
        echo "would configure the sshd and recidive jails once fail2ban is installed"
    else
        mkdir -p /etc/fail2ban/jail.d
        put /etc/fail2ban/jail.d/labman-sshd.local 0644 <<EOF && changed=1
[sshd]
enabled = true
backend = systemd
port = ssh
banaction = %(banaction_allports)s
bantime = 1h
findtime = 10m
maxretry = 5
ignoreip = $ignoreip
EOF
        put /etc/fail2ban/jail.d/labman-recidive.local 0644 <<EOF && changed=1
[recidive]
enabled = true
logpath = /var/log/fail2ban.log
banaction = %(banaction_allports)s
bantime = 1d
findtime = 1d
maxretry = 5
ignoreip = $ignoreip
EOF
        if [ "$dry" != "1" ]; then
            systemctl enable fail2ban >/dev/null 2>&1 || true
            if [ "$changed" = "1" ]; then systemctl restart fail2ban; else systemctl start fail2ban; fi
            echo "+ fail2ban is enabled and running"
        fi
    fi
else
    echo "skipped (fail2ban is switched off for this run)"
fi

# ---- needrestart, apparmor

echo
echo "== needrestart and AppArmor"
if [ "$is_pve" = "1" ]; then
    echo "Proxmox: needrestart keeps its defaults and AppArmor profiles are left alone (guests rely on them)"
else
    mkdir -p /etc/needrestart/conf.d 2>/dev/null || true
    # Docker and containerd are never restarted: restarting the daemon restarts every container on the machine.
    put /etc/needrestart/conf.d/50-labman.conf 0644 <<'EOF' || true
# Managed by LabMan's baseline script.
$nrconf{restart} = 'a';
$nrconf{override_rc}->{qr(^docker)} = 0;
$nrconf{override_rc}->{qr(^containerd)} = 0;
EOF
    complaining=$(aa-status --complaining 2>/dev/null | head -n 1 | tr -d '[:space:]' || true)
    case "$complaining" in
        [1-9]*)
            if [ "$dry" = "1" ]; then
                echo "would switch $complaining AppArmor profile(s) from complain to enforce"
            else
                aa-enforce /etc/apparmor.d/* >/dev/null 2>&1 || true
                echo "+ AppArmor profiles set to enforce (best effort)"
            fi ;;
        *) echo "no AppArmor profiles in complain mode" ;;
    esac
fi

# ---- node exporter

echo
echo "== node exporter"
if [ "$dry" = "1" ]; then
    systemctl is-active prometheus-node-exporter >/dev/null 2>&1 && echo "running" || echo "would enable and start prometheus-node-exporter"
else
    systemctl enable --now prometheus-node-exporter >/dev/null 2>&1
    ok=0
    for _ in 1 2 3 4 5; do
        if curl -fsS -o /dev/null http://127.0.0.1:9100/metrics; then ok=1; break; fi
        sleep 3
    done
    if [ "$ok" = "1" ]; then echo "+ metrics answer on http://127.0.0.1:9100/metrics"; else echo "! the node exporter does not answer on port 9100" >&2; exit 1; fi
fi

# ---- sysctl

echo
echo "== sysctl"
if put /etc/sysctl.d/99-labman-baseline.conf 0644 <<'EOF'
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
kernel.kptr_restrict = 2
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.tcp_syncookies = 1
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
EOF
then
    [ "$dry" = "1" ] || { sysctl --system >/dev/null 2>&1; echo "+ settings loaded"; }
else
    echo "already in place"
fi

# ---- reboot

echo
if [ -f /var/run/reboot-required ]; then
    if [ "$reboot" = "1" ] && [ "$dry" != "1" ]; then
        shutdown -r +1 "Reboot requested by LabMan's baseline script" >/dev/null 2>&1
        echo "RESULT: a reboot is required and has been scheduled for one minute from now"
    elif [ "$reboot" = "1" ]; then
        echo "RESULT: a reboot is required and would be scheduled"
    else
        echo "RESULT: a reboot is required (not requested: reboot it when it suits you)"
    fi
else
    echo "RESULT: no reboot needed"
fi
