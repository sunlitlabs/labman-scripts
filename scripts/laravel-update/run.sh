#!/usr/bin/env bash
# Update a Laravel app that runs from a git checkout. LabMan runs this as APP_USER.
# Steps: pull (fast-forward only, so local edits are never overwritten), composer install without dev
# tools, build the assets, migrate, rebuild the caches, restart the queue workers.

php="${PHP_BIN:-php}"
cd "$APP_PATH"

if [ ! -f artisan ]; then
    echo "$APP_PATH does not look like a Laravel app (no artisan file)" >&2
    exit 2
fi

step() { printf '\n== %s ==\n' "$1"; }

if [ "${LABMAN_DRY_RUN:-0}" = "1" ]; then
    step "Dry run: what a real run would do"
    git fetch --quiet
    echo "current: $(git rev-parse --short HEAD)  upstream: $(git rev-parse --short '@{u}')"
    git log --oneline 'HEAD..@{u}' | head -n 20
    echo "would run: git pull --ff-only; composer install; $([ "${BUILD_ASSETS:-1}" = "1" ] && echo 'npm ci && npm run build; ')artisan migrate, caches, queue:restart"
    exit 0
fi

step "Pull the latest code"
git pull --ff-only

step "Install PHP packages"
composer install --no-dev --optimize-autoloader --no-interaction

if [ "${BUILD_ASSETS:-1}" = "1" ]; then
    step "Build the assets"
    npm ci
    npm run build
fi

step "Run the database migrations"
"$php" artisan migrate --force --no-interaction

step "Rebuild the caches"
for cmd in config:cache route:cache view:cache event:cache; do
    "$php" artisan "$cmd" --no-interaction
done

step "Restart the queue workers"
"$php" artisan queue:restart --no-interaction

echo
echo "RESULT: updated to $(git rev-parse --short HEAD)"
