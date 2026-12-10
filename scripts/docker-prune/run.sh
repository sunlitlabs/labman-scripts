#!/bin/sh
# Reclaim Docker disk space. Volumes are never touched.

echo "== Before =="
docker system df

if [ "${LABMAN_DRY_RUN:-0}" = "1" ]; then
    echo
    echo "dry run: nothing was removed"
    exit 0
fi

echo
echo "== Cleaning =="
docker container prune -f
if [ "${ALL_UNUSED_IMAGES:-0}" = "1" ]; then
    docker image prune -a -f
else
    docker image prune -f
fi
docker builder prune -f

echo
echo "== After =="
docker system df
