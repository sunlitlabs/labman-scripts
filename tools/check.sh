#!/bin/sh
# Checks every script in scripts/: it has a manifest and a run.sh, the manifest has the required keys,
# the script parses, and (when shellcheck is installed) it passes shellcheck.
# Usage: tools/check.sh

root=$(cd "$(dirname "$0")/.." && pwd)
fail=0

for dir in "$root"/scripts/*/; do
    key=$(basename "$dir")
    manifest="$dir/script.yml"
    script="$dir/run.sh"

    case "$key" in
        *[!a-z0-9-]*|-*) echo "FAIL $key: the folder name may only contain a-z, 0-9 and -"; fail=1; continue ;;
    esac
    [ -f "$manifest" ] || { echo "FAIL $key: script.yml is missing"; fail=1; continue; }
    [ -f "$script" ] || { echo "FAIL $key: run.sh is missing"; fail=1; continue; }

    for required in name description; do
        grep -q "^$required: " "$manifest" || { echo "FAIL $key: script.yml has no '$required:'"; fail=1; }
    done

    shell=$(sed -n 's/^shell: *//p' "$manifest" | head -n 1)
    [ -n "$shell" ] || shell=bash
    case "$shell" in
        bash|sh) ;;
        *) echo "FAIL $key: shell must be bash or sh"; fail=1; continue ;;
    esac

    "$shell" -n "$script" || { echo "FAIL $key: run.sh does not parse with $shell"; fail=1; }

    if command -v shellcheck >/dev/null 2>&1; then
        # The variables a script receives from LabMan are set outside the file, so SC2154 is expected.
        shellcheck -S warning -s "$shell" -e SC2154 "$script" || { echo "FAIL $key: shellcheck"; fail=1; }
    fi

    echo "ok   $key"
done

exit "$fail"
