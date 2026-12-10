#!/bin/sh
# Status of one unit, or every failed unit.

if ! command -v systemctl >/dev/null 2>&1; then
    echo "systemctl is not available on this machine" >&2
    exit 2
fi

if [ -n "${UNIT:-}" ]; then
    systemctl --no-pager --lines=15 status "$UNIT" || true
else
    echo "failed units:"
    systemctl --no-pager --failed --no-legend || true
fi
