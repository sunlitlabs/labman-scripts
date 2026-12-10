#!/bin/sh
# Restart one systemd unit.

if ! command -v systemctl >/dev/null 2>&1; then
    echo "systemctl is not available on this machine" >&2
    exit 2
fi

if [ "${LABMAN_DRY_RUN:-0}" = "1" ]; then
    echo "would restart $UNIT; it is currently:"
    systemctl is-active "$UNIT" || true
    exit 0
fi

systemctl restart "$UNIT"
sleep 2
systemctl --no-pager --lines=10 status "$UNIT" || true
systemctl is-active --quiet "$UNIT"
