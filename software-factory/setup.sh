#!/usr/bin/env bash
# One-time (idempotent) prep for the software-factory watcher on mypc.
# No sudo needed. Run from anywhere: ./software-factory/setup.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sf="$(cd "$here/../.." && pwd)/software-factory"
link="$sf/containers/watcher/.env"

[[ -d "$sf/.git" ]] || { echo "clone adamsuk/software-factory to $sf first" >&2; exit 1; }

if [[ ! -f "$here/.env" ]]; then
  install -m 0600 "$here/.env.example" "$here/.env"
  echo "created $here/.env from .env.example: fill in the App and Claude values"
fi
chmod 0600 "$here/.env"

# Upstream compose reads containers/watcher/.env (git-ignored there).
if [[ -e "$link" && ! -L "$link" ]]; then
  echo "$link exists and is not a symlink; move it aside first" >&2; exit 1
fi
ln -sfn "$here/.env" "$link"
echo "linked $link -> $here/.env"

mkdir -p "$HOME/.factory-secrets" && chmod 0700 "$HOME/.factory-secrets"

# Read values the way compose's env_file does (KEY=value, unquoted, spaces
# allowed), not by sourcing: FACTORY_REPOS holds a space-separated list.
envval() { sed -n "s/^$1=//p" "$here/.env" | tail -n1; }

missing=()
for v in FACTORY_GH_APP_ID FACTORY_GH_APP_INSTALLATION_ID FACTORY_GH_APP_KEY_HOST_FILE FACTORY_PROVIDER; do
  [[ -n "$(envval "$v")" ]] || missing+=("$v")
done
provider="$(envval FACTORY_PROVIDER)"
key="$(envval FACTORY_GH_APP_KEY_HOST_FILE)"
[[ "$provider" != claudecode || -n "$(envval CLAUDE_CODE_OAUTH_TOKEN)" ]] || missing+=(CLAUDE_CODE_OAUTH_TOKEN)
[[ -z "$key" || -f "$key" ]] || missing+=("key file $key")

if (( ${#missing[@]} )); then
  printf 'still to fill in: %s\n' "${missing[@]}"; exit 2
fi
echo "ready: cd $here && docker compose up -d --build"
