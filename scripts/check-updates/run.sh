#!/bin/sh
# What would an update install? Supports apt, dnf, yum, apk and zypper.

if command -v apt-get >/dev/null 2>&1; then
    echo "package manager: apt"
    DEBIAN_FRONTEND=noninteractive apt-get update -qq
    apt list --upgradable 2>/dev/null | grep -v '^Listing' || true
elif command -v dnf >/dev/null 2>&1; then
    echo "package manager: dnf"
    dnf -q check-update || [ $? -eq 100 ]
elif command -v yum >/dev/null 2>&1; then
    echo "package manager: yum"
    yum -q check-update || [ $? -eq 100 ]
elif command -v apk >/dev/null 2>&1; then
    echo "package manager: apk"
    apk update -q
    apk version -l '<' || true
elif command -v zypper >/dev/null 2>&1; then
    echo "package manager: zypper"
    zypper --quiet --non-interactive list-updates
else
    echo "no supported package manager found" >&2
    exit 2
fi

if [ -f /var/run/reboot-required ]; then
    echo
    echo "A reboot is already pending on this machine."
fi
