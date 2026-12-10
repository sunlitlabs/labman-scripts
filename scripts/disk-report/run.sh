#!/bin/sh
# Disk and inode usage, then the biggest directories under PATH_TO_SCAN. Read-only.

path="${PATH_TO_SCAN:-/var}"
top="${TOP:-10}"

echo "== Filesystems =="
df -h -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -h

echo
echo "== Inodes =="
df -i -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null || df -i

echo
echo "== Largest under $path =="
if [ ! -d "$path" ]; then
    echo "$path is not a directory" >&2
    exit 2
fi
# -x stays on one filesystem; errors from unreadable paths are not interesting here.
du -xk -d 1 "$path" 2>/dev/null | sort -rn | head -n "$((top + 1))" | awk '{ printf "%8.1f MB  %s\n", $1 / 1024, $2 }'
