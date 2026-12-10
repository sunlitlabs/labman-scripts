#!/bin/sh
# A read-only summary of the machine.

section() { printf '\n== %s ==\n' "$1"; }

section "Host"
echo "name:    $(hostname)"
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    echo "os:      ${PRETTY_NAME:-unknown}"
fi
echo "kernel:  $(uname -sr) ($(uname -m))"
echo "uptime:  $(uptime 2>/dev/null | sed 's/^ *//')"

section "CPU and memory"
if [ -r /proc/cpuinfo ]; then
    echo "cpus:    $(grep -c '^processor' /proc/cpuinfo)"
fi
if command -v free >/dev/null 2>&1; then
    free -h
elif [ -r /proc/meminfo ]; then
    grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree)' /proc/meminfo
fi

section "Disks"
df -hT -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -h

section "Addresses"
if command -v ip >/dev/null 2>&1; then
    ip -brief address 2>/dev/null | grep -v '^lo ' || true
else
    hostname -I 2>/dev/null || true
fi

if [ -f /var/run/reboot-required ]; then
    section "Pending"
    echo "a reboot is required"
fi
