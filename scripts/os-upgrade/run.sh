#!/bin/sh
# Operating system version upgrade for Debian-family machines: Ubuntu (LTS to LTS) and Proxmox VE (major versions).
# LABMAN_DRY_RUN=1 is the audit: it reports and changes nothing. A real run needs CONFIRM=UPGRADE.
# Machines are done one after the other by LabMan. On a Proxmox cluster, move the guests off a node first.

dry="${LABMAN_DRY_RUN:-0}"
confirm="${CONFIRM:-}"
reboot="${REBOOT:-0}"
min_free="${MIN_FREE_GB:-5}"

if [ ! -f /etc/debian_version ]; then
    echo "This script supports Debian-family machines only." >&2
    exit 2
fi
export DEBIAN_FRONTEND=noninteractive

is_pve=0
command -v pveversion >/dev/null 2>&1 && is_pve=1
. /etc/os-release
current="$NAME $VERSION_ID (${VERSION_CODENAME:-unknown})"

# ---- audit

free_kb=$(df -Pk / | awk 'NR==2 {print $4}')
free_gb=$((free_kb / 1048576))
held=$(dpkg --get-selections 2>/dev/null | awk '$2 == "hold" {print $1}')

echo "machine: $current$([ "$is_pve" = 1 ] && echo ', Proxmox VE')"
echo "free space on /: ${free_gb} GB (needs at least ${min_free} GB)"
if [ -n "$held" ]; then
    echo "held packages: $(echo "$held" | tr '\n' ' ')"
else
    echo "held packages: none"
fi

if [ "$is_pve" = "1" ]; then
    echo "Proxmox: $(pveversion 2>/dev/null)"
    echo "running VMs: $(qm list 2>/dev/null | grep -c running || true)"
    echo "running containers: $(pct list 2>/dev/null | grep -c running || true)"
    echo "note: migrate VMs and containers to another node before upgrading a cluster node"
elif [ "$ID" = "ubuntu" ]; then
    if command -v do-release-upgrade >/dev/null 2>&1; then
        if out=$(do-release-upgrade -c 2>&1); then
            echo "release upgrade offered: yes"
        else
            echo "release upgrade offered: no"
        fi
        echo "$out" | sed 's/^/  /'
    else
        echo "release upgrade offered: unknown (update-manager-core is not installed yet; a real run installs it)"
    fi
fi

if [ "$dry" = "1" ]; then
    echo
    echo "RESULT: audit only, nothing was changed"
    exit 0
fi

# ---- checks before a real run

echo
if [ "$(echo "$confirm" | tr '[:lower:]' '[:upper:]')" != "UPGRADE" ]; then
    echo "Not upgraded: OS version upgrades cannot be undone, so type UPGRADE in the confirmation field to allow this." >&2
    exit 3
fi
if [ "$free_gb" -lt "$min_free" ]; then
    echo "Not upgraded: only ${free_gb} GB free on /, ${min_free} GB are needed. Free up space first." >&2
    exit 3
fi

upgraded=0

# ---- Ubuntu

if [ "$is_pve" = "0" ] && [ "$ID" = "ubuntu" ]; then
    apt-get update -qq
    apt-get -y install update-manager-core
    if grep -q '^Prompt=' /etc/update-manager/release-upgrades 2>/dev/null; then
        cp -p /etc/update-manager/release-upgrades /etc/update-manager/release-upgrades.bak
        sed -i 's/^Prompt=.*/Prompt=lts/' /etc/update-manager/release-upgrades
    else
        echo 'Prompt=lts' >> /etc/update-manager/release-upgrades
    fi
    echo "running do-release-upgrade (non-interactive)..."
    do-release-upgrade -f DistUpgradeViewNonInteractive
    upgraded=1

# ---- Proxmox VE

elif [ "$is_pve" = "1" ]; then
    major=$(dpkg-query -W -f='${Version}' proxmox-ve | cut -d. -f1)
    next_major=$((major + 1))
    codename=${VERSION_CODENAME}
    case "$codename" in
        buster) next=bullseye ;;
        bullseye) next=bookworm ;;
        bookworm) next=trixie ;;
        *)
            echo "No known upgrade path from Proxmox VE $major ($codename). Supported: 6 to 7, 7 to 8, 8 to 9." >&2
            exit 3 ;;
    esac
    checker="pve${major}to${next_major}"

    apt-get update -qq
    apt-get -y install "$checker" || echo "(the checker package $checker could not be installed)"
    if [ -x "/usr/bin/$checker" ]; then
        echo "running $checker --full..."
        out=$("/usr/bin/$checker" --full 2>&1 || true)
        echo "$out"
        if echo "$out" | grep -q '\[FAIL\]'; then
            echo "Not upgraded: the Proxmox upgrade checker found blocking [FAIL] items (above). Fix them first." >&2
            exit 3
        fi
    else
        echo "WARNING: the upgrade checker $checker is not available here, so there is no pre-flight check."
    fi

    echo "switching the apt sources from $codename to $next..."
    stamp=$(date +%Y%m%d%H%M%S)
    for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
        [ -f "$f" ] || continue
        cp -p "$f" "$f.bak.$stamp"
        sed -i "s/\\b$codename\\b/$next/g" "$f"
    done
    apt-get update -qq
    apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold dist-upgrade
    echo "Proxmox VE $major -> $next_major ($codename -> $next)"
    upgraded=1

else
    echo "WARNING: automated OS version upgrades support Ubuntu and Proxmox only; $NAME is skipped. Upgrade it by hand."
    echo "RESULT: nothing was done"
    exit 0
fi

# ---- reboot

echo
if [ "$upgraded" = "1" ]; then
    if [ "$reboot" = "1" ]; then
        shutdown -r +1 "Reboot after the OS upgrade, requested by LabMan" >/dev/null 2>&1
        echo "RESULT: upgraded; a reboot is scheduled for one minute from now"
    else
        echo "RESULT: upgraded; reboot to activate the new release"
    fi
fi
