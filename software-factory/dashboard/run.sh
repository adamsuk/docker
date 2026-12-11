#!/usr/bin/env bash
# Entry point of the dashboard service (docker-compose.yml). The dashboard
# (python -m dashboard) reads GitHub only through `gh api graphql`, so it needs
# a token. This mints a software-factory-line[bot] installation token with the
# factory's own scripts/gh-app-token.sh, keeps it in a file on a tmpfs, and
# refreshes it every 45 minutes (they last an hour). A `gh` shim on PATH reads
# the file on every call, so the long-running server always has a fresh token.
# No token is ever printed.
set -euo pipefail

tok=/run/dashboard/token
mint() {
  local t
  t=$(bash /opt/software-factory/scripts/gh-app-token.sh) || return 1
  [[ $t == ghs_* ]] || return 1
  umask 077; printf '%s' "$t" > "$tok.new" && mv "$tok.new" "$tok"
}
until mint; do echo "dashboard: token mint failed, retrying in 60s" >&2; sleep 60; done
( while sleep 2700; do mint || echo "dashboard: token refresh failed" >&2; done ) &

mkdir -p /run/dashboard/bin
cat > /run/dashboard/bin/gh <<'SHIM'
#!/bin/sh
GH_TOKEN=$(cat /run/dashboard/token) exec /usr/local/bin/gh "$@"
SHIM
chmod 755 /run/dashboard/bin/gh
export PATH=/run/dashboard/bin:$PATH

cd /app
exec python3 -m dashboard serve --host 0.0.0.0 --port 8787 --ttl "${DASHBOARD_TTL:-60}" --refresh "${DASHBOARD_REFRESH:-60}"
