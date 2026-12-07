# software-factory watcher

## Purpose
Runs the [adamsuk/software-factory](https://github.com/adamsuk/software-factory) watcher (main + build lanes, Docker-in-Docker sidecar, egress proxy) on **mypc**, so the factory works its backlog whenever the machine is on.

## Host
- **mypc** (not `server`): Ubuntu 26.04, GTX 1070 8 GB, LAN 192.168.68.95.
- Run exactly **one** copy of the watcher across all hosts: the lane lock is a file in a volume and does not span hosts. Stop it elsewhere before starting here.

## Key Files
- `docker-compose.yml` — `include:`s upstream `../../software-factory/containers/watcher/compose.yaml` (expects both repos cloned side by side in `~/Documents/repos`).
- `.env.example` — every variable, no secrets. `.env` (untracked, 0600) holds the real values.
- `setup.sh` — creates `.env`, symlinks upstream's `containers/watcher/.env` to it, checks what's still missing.
- GitHub App key: `~/.factory-secrets/gh-app-key.pem` (0600), mounted read-only.

## Access
- No ports. Watch it with logs:
  - `docker compose logs -f watcher-main watcher-build`
  - `docker compose ps`

## Usage
```bash
./setup.sh                      # once, and after editing .env
docker compose build dind-setup # rebuild after `git pull` in software-factory
docker compose up -d            # start / apply .env changes
docker compose stop             # pause
```
Don't use `up -d --build` for now: three services build the same image tag in parallel and the last one fails with "image already exists" (adamsuk/software-factory#597). Building one service builds the shared image.
Never `docker compose down -v`: it deletes the state volume and the ledger.

## Dependencies
- Docker + compose + buildx (`ollama/mypc/install-docker.sh`), enabled at boot; every service is `restart: unless-stopped`, so the factory comes back after a reboot.
- GitHub App **software-factory-line[bot]**: the watcher writes only as the bot. Anything pushed to adamsuk/software-factory (commits, PRs, issues) goes out as that bot, never a personal account.
- Ollama on this host (`ollama/mypc/`) once the provider is switched to opencode.

## Provider
- **Now:** `FACTORY_PROVIDER=claudecode` (station image ships Claude Code; needs `CLAUDE_CODE_OAUTH_TOKEN`).
- **Planned:** `opencode` → local Ollama (`ollama/qwen3:8b`). Blocked on a factory ticket that adds the opencode CLI to the station image, forwards `OPENCODE_CONFIG_CONTENT`, and lets extra egress-allowlist entries (this host's IP) be set from env. Once merged, set in `.env`:
  - `FACTORY_PROVIDER=opencode`, `FACTORY_MODEL=ollama/qwen3:8b`
  - `OPENCODE_CONFIG_CONTENT` with an `ollama` provider (`@ai-sdk/openai-compatible`, baseURL `http://192.168.68.95:11434/v1`)
  - the allowlist entry `^192\.168\.68\.95$`

## Important Notes
- Working hours: `FACTORY_WATCH_HOURS=00-24` (whenever mypc is on).
- Stations reach the internet only through the egress proxy allowlist (upstream `containers/egress-proxy/allowlist.txt`).
