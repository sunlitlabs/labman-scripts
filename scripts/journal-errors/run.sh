#!/bin/sh
# Error-level (and worse) lines from the journal.

if ! command -v journalctl >/dev/null 2>&1; then
    echo "journalctl is not available on this machine" >&2
    exit 2
fi

journalctl --no-pager -p err --since "${SINCE:-1 hour ago}" -n "${LINES:-100}" || true
