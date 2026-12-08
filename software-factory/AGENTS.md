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

### Budget
Without a budget file the watcher's run caps are 0/0 and it does no agent work (logs: `skip grok: budget left=0`).
- `factory-budget.example.json` (tracked) holds the starting values: 6 runs/day, 30/week, 1 per loop, 2 issues in flight, 8 CodeRabbit requests/hour, no merge-protected issues.
- `factory-budget.json` (untracked) is the live copy. After editing it, install it into the shared state volume (read on the next cycle, no restart):
```bash
docker compose cp factory-budget.json watcher-main:/srv/factory/home/factory-budget.json
docker compose exec -u 0 watcher-main chown factory:factory /srv/factory/home/factory-budget.json
```
- With `claudecode`, each run uses the Claude subscription behind `CLAUDE_CODE_OAUTH_TOKEN`.
- Bursts: to spend spare tokens, copy a higher-cap budget into the volume (same two commands), then put the normal one back with `./restore-budget.sh`, which installs `factory-budget.json`. To end a burst on a schedule, without depending on a shell staying open: `systemd-run --user --on-calendar='YYYY-MM-DD HH:MM UTC' --timer-property=Persistent=true "$PWD/restore-budget.sh"`. The timer is lost on reboot, and only runs while you're logged in (no lingering). Setting `"period_start": "YYYY-MM-DD"` in the normal budget restarts the weekly count from that day, so the burst's runs don't stall the rest of the week.
- The build lane runs one build per cycle (hard-coded) until adamsuk/software-factory#614 adds `max_builds_per_cycle`.
- Steering: the watcher picks up `priority: next` issues first, then `priority: P0`-`P3`, then oldest first (adamsuk/software-factory#598). Labels only reorder the queue; they never make an issue eligible.
- `focus_issues` (optional, e.g. `["adamsuk/software-factory#598"]`) is the hard override: it limits triage, builds and PR work to those issues and the PRs that close them; everything else waits. Remove the key once the focused issues are merged.

### Known limitation
`@coderabbitai` trigger comments (crresume) are posted without the App token because CodeRabbit ignores bots, and the compose setup has no personal `gh` login, so they fail (`comment failed … crresume failed`). Everything else posts as the bot.

## Dependencies
- Docker + compose + buildx (`ollama/mypc/install-docker.sh`), enabled at boot; every service is `restart: unless-stopped`, so the factory comes back after a reboot.
- GitHub App **software-factory-line[bot]**: the watcher writes only as the bot. Anything pushed to adamsuk/software-factory (commits, PRs, issues) goes out as that bot, never a personal account.
- Ollama on this host (`ollama/mypc/`) once the provider is switched to opencode.

## Provider
- **Now:** `FACTORY_PROVIDER=claudecode` (station image ships Claude Code; needs `CLAUDE_CODE_OAUTH_TOKEN`).
- **Planned:** everything on `opencode` → this host's Ollama, no Claude. Waits on two factory tickets:
  - adamsuk/software-factory#596: opencode CLI in the station image, `OPENCODE_CONFIG_CONTENT` pass-through, extra egress-allowlist entries from env (`FACTORY_EGRESS_ALLOW_EXTRA`).
  - adamsuk/software-factory#617: per-kind models (`FACTORY_MODEL_<KIND>`) and one agent run at a time across both lanes (`FACTORY_SINGLE_AGENT_RUN=1`).
- Model per job (decided 2026-12-08). Only tool-calling models work with opencode; tested on this host: qwen3:8b, gemma4:e4b and llama3.1:8b can, qwen2.5-coder, deepseek-r1 and qwen2.5-coder:1.5b can't.

  | Jobs | Model |
  |---|---|
  | build, fix, conflict, foreman (writes code) | `ollama/qwen3:8b` |
  | triage, plan, review (reads and judges) | `ollama/gemma4:e4b` |

- One run at a time: the GPU holds one model (`OLLAMA_MAX_LOADED_MODELS=1`, `OLLAMA_NUM_PARALLEL=1`), so `FACTORY_SINGLE_AGENT_RUN=1` keeps the two lanes from competing. Switching models costs a few seconds per run.
- Context: Ollama runs at 20k (`ollama/mypc/override.conf`), which fits qwen3:8b fully in 8 GB of VRAM.
- To switch once both tickets merge: uncomment the "Local models" block in `.env`, `git pull` in software-factory, then `docker compose build dind-setup && docker compose up -d`. Expect weaker reviews and more escalations than with Claude.

## Important Notes
- Working hours: `FACTORY_WATCH_HOURS=00-24` (whenever mypc is on).
- Stations reach the internet only through the egress proxy allowlist (upstream `containers/egress-proxy/allowlist.txt`).
