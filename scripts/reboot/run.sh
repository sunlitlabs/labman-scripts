#!/bin/sh
# Schedule a reboot (not an immediate one), so this script can finish and report back first.

only="${ONLY_IF_NEEDED:-1}"
delay="${DELAY_MINUTES:-1}"

pending=0
if [ -f /var/run/reboot-required ]; then
    pending=1
elif command -v needs-restarting >/dev/null 2>&1 && ! needs-restarting -r >/dev/null 2>&1; then
    pending=1
fi

if [ "$only" = "1" ] && [ "$pending" = "0" ]; then
    echo "no reboot is pending: leaving the machine up"
    exit 0
fi

if [ "$LABMAN_DRY_RUN" = "1" ]; then
    echo "would reboot $(hostname) in $delay minute(s) (reboot pending: $pending)"
    exit 0
fi

echo "rebooting $(hostname) in $delay minute(s)"
if command -v shutdown >/dev/null 2>&1; then
    shutdown -r "+$delay" "Reboot scheduled by LabMan (run ${LABMAN_RUN_ID:-?})"
else
    # BusyBox style systems: sleep in the background, then reboot.
    (sleep "$((delay * 60))"; reboot) >/dev/null 2>&1 &
fi
