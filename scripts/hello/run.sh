#!/bin/sh
# Connection test. Changes nothing.

echo "host:     $(hostname)"
echo "user:     $(id -un) (uid $(id -u))"
echo "time:     $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
echo "labman:   run ${LABMAN_RUN_ID:-?} for ${LABMAN_HOST:-?}"

if [ "${CHECK_SUDO:-0}" = "1" ]; then
    if command -v sudo >/dev/null 2>&1; then
        if sudo -n true 2>/dev/null; then
            echo "sudo:     works without a password"
        else
            echo "sudo:     present, but asks for a password (scripts that need sudo will fail)"
        fi
    else
        echo "sudo:     not installed"
    fi
fi
