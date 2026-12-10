#!/bin/sh
# Docker Engine from Docker's official apt repository, with what Coolify needs on a remote server.
# LABMAN_DRY_RUN=1 only reports what would be installed and written.

dry="${LABMAN_DRY_RUN:-0}"
manage_daemon="${MANAGE_DAEMON_JSON:-1}"
log_size="${LOG_MAX_SIZE:-10m}"
log_files="${LOG_MAX_FILE:-3}"

. /etc/os-release
case "$ID" in
    ubuntu|debian) ;;
    *)
        echo "This script supports Ubuntu and Debian only (this is $NAME)." >&2
        exit 2 ;;
esac
export DEBIAN_FRONTEND=noninteractive

arch=$(dpkg --print-architecture)
codename=${VERSION_CODENAME}
keyring=/etc/apt/keyrings/docker.asc
prereq="ca-certificates curl gnupg git wget jq"
engine="docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin"

missing=""
for p in $prereq $engine; do
    dpkg-query -W -f='${db:Status-Abbrev}' "$p" 2>/dev/null | grep -q '^ii' || missing="$missing $p"
done

if [ "$dry" = "1" ]; then
    echo "DRY RUN: nothing is changed."
    echo "machine: $NAME $VERSION_ID ($codename), $arch"
    echo "would install:${missing:- nothing, everything is already installed}"
    [ -f /etc/apt/sources.list.d/docker.list ] && echo "docker apt repository: present" || echo "would add the docker apt repository"
    if [ "$manage_daemon" = "1" ]; then
        if [ -f /etc/docker/daemon.json ]; then echo "would replace /etc/docker/daemon.json"; else echo "would write /etc/docker/daemon.json"; fi
    fi
    command -v docker >/dev/null 2>&1 && echo "installed now: $(docker --version)"
    exit 0
fi

# Prerequisites and Coolify's tools
apt-get update -qq
apt-get -y -o DPkg::Lock::Timeout=300 install $prereq

# Docker's signing key and repository
install -m 0755 -d /etc/apt/keyrings
curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o "$keyring"
chmod 0644 "$keyring"
echo "deb [arch=$arch signed-by=$keyring] https://download.docker.com/linux/$ID $codename stable" > /etc/apt/sources.list.d/docker.list
apt-get update -qq

# daemon.json goes in before the engine, so a fresh install starts with it and needs no restart.
restart=0
if [ "$manage_daemon" = "1" ]; then
    mkdir -p /etc/docker
    tmp=$(mktemp)
    cat > "$tmp" <<EOF
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "$log_size",
    "max-file": "$log_files"
  },
  "live-restore": true
}
EOF
    if [ ! -f /etc/docker/daemon.json ] || ! cmp -s "$tmp" /etc/docker/daemon.json; then
        install -m 0644 -o root -g root "$tmp" /etc/docker/daemon.json
        echo "+ wrote /etc/docker/daemon.json"
        restart=1
    fi
    rm -f "$tmp"
fi

apt-get -y -o DPkg::Lock::Timeout=300 install $engine
systemctl enable --now containerd docker >/dev/null 2>&1
if [ "$restart" = "1" ] && systemctl is-active docker >/dev/null 2>&1; then
    systemctl restart docker
fi

echo
echo "docker: $(docker info --format '{{.ServerVersion}}')"
echo "compose plugin: $(docker compose version --short)"
echo
echo "RESULT: Docker is ready. To use this machine with Coolify, add it there as a server:"
echo "  address: $(hostname -I 2>/dev/null | awk '{print $1}'), port 22, the user LabMan's machine users gave Coolify, and its private key"
