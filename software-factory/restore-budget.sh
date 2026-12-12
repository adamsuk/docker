#!/usr/bin/env bash
# Install factory-budget.json (the normal budget) into the watcher's state volume.
# Used to end a temporary burst budget; safe to run any time.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
docker compose cp factory-budget.json watcher-main:/srv/factory/home/factory-budget.json
docker compose exec -T -u 0 watcher-main chown factory:factory /srv/factory/home/factory-budget.json
echo "normal budget installed $(date -u +%FT%TZ)"
