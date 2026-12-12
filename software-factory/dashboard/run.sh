#!/usr/bin/env bash
# Entry point of the dashboard service (docker-compose.yml). The dashboard
# (python -m dashboard) reads GitHub only through `gh api graphql`, so it needs
# a token. This mints a software-factory-line[bot] installation token with the
# factory's own scripts/gh-app-token.sh, keeps it in a file on a tmpfs, and
# refreshes it every 10 minutes, and the shim re-mints on a 401. A `gh` shim on PATH reads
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
( while sleep 600; do mint || echo "dashboard: token refresh failed" >&2; done ) &

mkdir -p /run/dashboard/bin
cat > /run/dashboard/bin/gh <<'SHIM'
#!/bin/bash
# Retry once with a freshly minted token if the stored one is refused.
out=$(GH_TOKEN=$(cat /run/dashboard/token) /usr/local/bin/gh "$@" 2>/run/dashboard/err) && { printf '%s' "$out"; exit 0; }
if grep -q 'HTTP 401' /run/dashboard/err; then
  t=$(bash /opt/software-factory/scripts/gh-app-token.sh) && [[ $t == ghs_* ]] && { umask 077; printf '%s' "$t" > /run/dashboard/token; }
  exec env GH_TOKEN="$(cat /run/dashboard/token)" /usr/local/bin/gh "$@"
fi
cat /run/dashboard/err >&2; exit 1
SHIM
chmod 755 /run/dashboard/bin/gh
export PATH=/run/dashboard/bin:$PATH

cd /app
exec python3 -m dashboard serve --host 0.0.0.0 --port 8787 --ttl "${DASHBOARD_TTL:-60}" --refresh "${DASHBOARD_REFRESH:-60}"
