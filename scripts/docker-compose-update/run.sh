#!/bin/sh
# docker compose pull + up -d for one project (optionally one service).

cd "$PROJECT_DIR"

if docker compose version >/dev/null 2>&1; then
    compose="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
    compose="docker-compose"
else
    echo "neither 'docker compose' nor 'docker-compose' is installed" >&2
    exit 2
fi

service="${SERVICE:-}"

if [ "${LABMAN_DRY_RUN:-0}" = "1" ]; then
    echo "would pull and recreate ${service:-every service} in $PROJECT_DIR"
    # shellcheck disable=SC2086
    $compose ps
    # shellcheck disable=SC2086
    $compose images
    exit 0
fi

# shellcheck disable=SC2086
$compose pull $service
# shellcheck disable=SC2086
$compose up -d --remove-orphans $service

if [ "${PRUNE_IMAGES:-0}" = "1" ]; then
    docker image prune -f
fi

echo
# shellcheck disable=SC2086
$compose ps
