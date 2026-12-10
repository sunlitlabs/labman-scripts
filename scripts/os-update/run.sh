#!/bin/sh
# Install package updates. LABMAN_DRY_RUN=1 only lists what would be installed.

dry="${LABMAN_DRY_RUN:-0}"
remove="${AUTOREMOVE:-0}"

if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    echo "package manager: apt"
    apt-get update -qq
    if [ "$dry" = "1" ]; then
        apt-get -s -o Dpkg::Options::=--force-confold upgrade | grep '^Inst' || echo "nothing to install"
    else
        apt-get -y -o Dpkg::Options::=--force-confold upgrade
        [ "$remove" = "1" ] && apt-get -y autoremove
    fi
elif command -v dnf >/dev/null 2>&1; then
    echo "package manager: dnf"
    if [ "$dry" = "1" ]; then
        dnf -q check-update || [ $? -eq 100 ]
    else
        dnf -y upgrade
        [ "$remove" = "1" ] && dnf -y autoremove
    fi
elif command -v yum >/dev/null 2>&1; then
    echo "package manager: yum"
    if [ "$dry" = "1" ]; then
        yum -q check-update || [ $? -eq 100 ]
    else
        yum -y update
    fi
elif command -v apk >/dev/null 2>&1; then
    echo "package manager: apk"
    apk update -q
    if [ "$dry" = "1" ]; then
        apk upgrade --simulate
    else
        apk upgrade
    fi
elif command -v zypper >/dev/null 2>&1; then
    echo "package manager: zypper"
    if [ "$dry" = "1" ]; then
        zypper --non-interactive --quiet list-updates
    else
        zypper --non-interactive update
    fi
else
    echo "no supported package manager found" >&2
    exit 2
fi

echo
if [ -f /var/run/reboot-required ]; then
    echo "RESULT: a reboot is required"
elif command -v needs-restarting >/dev/null 2>&1 && ! needs-restarting -r >/dev/null 2>&1; then
    echo "RESULT: a reboot is required"
else
    echo "RESULT: no reboot needed"
fi
