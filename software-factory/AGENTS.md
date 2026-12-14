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
- Sleep is blocked (`ollama/mypc/no-sleep.sh`): a suspend freezes the watchers mid-cycle (seen 2026-12-10, 12:02–13:40).
- GitHub App **software-factory-line[bot]**: the watcher writes only as the bot. Anything pushed to adamsuk/software-factory (commits, PRs, issues) goes out as that bot, never a personal account.
- Ollama on this host (`ollama/mypc/`): every agent run uses it.

## Provider
- **Now:** `FACTORY_PROVIDER=claudecode` (needs `CLAUDE_CODE_OAUTH_TOKEN`), both lanes in parallel (`FACTORY_SINGLE_AGENT_RUN=0`). Grok was used 2026-12-12 and parked on 2026-12-13; to use it again, follow the grok notes below and uncomment the grok lines and `COMPOSE_FILE` in `.env`.
- Grok (parked) setup: station bind mounts are resolved by the dind daemon, so the host's grok binary and login are copied into the shared `factory-work` volume, and `.env` points at those copies:
  `FACTORY_GROK_BIN=/srv/factory/work/grok/grok`, `FACTORY_GROK_AUTH_FILE=/srv/factory/work/grok/auth.json`.
  Copy (or refresh after `grok login` / a grok upgrade), owner 1000, auth 0600:
  `c=factory-watcher-watcher-main-1; docker exec $c mkdir -p /srv/factory/work/grok; docker cp -L ~/.grok/bin/grok $c:/srv/factory/work/grok/grok; docker cp ~/.grok/auth.json $c:/srv/factory/work/grok/auth.json; docker exec -u 0 $c sh -c 'chown -R 1000:1000 /srv/factory/work/grok; chmod 700 /srv/factory/work/grok; chmod 600 /srv/factory/work/grok/auth.json'`
  Builds stay on Claude Code: `build-lane.override.yml` (loaded by `COMPOSE_FILE` in `.env`) sets the build lane's provider, because the builder container doesn't take the grok login yet (exit 127, `env: 'grok'`).
  The login is a long-lived account credential the model can read inside the station (egress is proxy-limited); an `XAI_API_KEY` in `.env` takes precedence and is safer.
- **Local models (parked 2026-12-10):** opencode + this host's Ollama works end to end (adapter, proxy, `OPENCODE_CONFIG_CONTENT`, adamsuk/software-factory#596, #617, #628), but the models on the GTX 1070 were not good enough for real factory jobs. On 2026-12-09 gemma4:e4b and qwen3:8b each failed the CHANGELOG conflicts on #625/#626 (tool calls written as text, or summarising instead of editing).
- What a local eval harness found (real adapter in the real station image, CHANGELOG-conflict and docs tasks):
  - The station image has no ripgrep, so opencode's `grep`/`glob` always fail (adamsuk/software-factory#632).
  - Passing the prompt inline instead of as an attached file, plus "find it, read ~40 lines, make small exact edits" guidance, is what got models editing at all.
  - With both, gemma4:e4b solved the conflict exactly in 4 of 8 runs (about a minute each); the failures wrote the first tool call as text. On the docs task it made on-topic edits but rewrote surrounding text: 0 of 8 clean.
  - No help: Ollama's native API instead of `/v1`, temperature 0.2, retrying a run with no tool call. Thinking must stay on for gemma4.
- Next to try, if revisited: a ~14B model (`qwen3:14b`) with partial CPU offload, after #632 and an inline-prompt adapter change.
- Speeds, if revisited: on the GTX 1070 a model reload takes 25-110 s from the SATA SSD, and only one fits (`OLLAMA_MAX_LOADED_MODELS=1`). Measured 2026-12-09, all 100% on the GPU at 20k context:

  | Model | Generation | Prompt | Tool calls via opencode |
  |---|---|---|---|
  | `gemma4:e4b` | 62 tok/s | 1288 tok/s | yes |
  | `qwen3:8b` | 30 tok/s | 467 tok/s | yes |
  | `llama3.1:8b` | 32 tok/s | 491 tok/s | yes (native API test) |
  | `qwen2.5-coder:7b` | 34 tok/s | 558 tok/s | no: writes calls as text |
  | `deepseek-r1:8b` | - | - | no |

- Leave thinking on: `reasoningEffort: "none"` in the opencode model options stops gemma4 making tool calls (qwen3 copes either way).
- On local models, one run at a time: `FACTORY_SINGLE_AGENT_RUN=1` keeps the two lanes from competing for the GPU. `OLLAMA_KEEP_ALIVE=30m` (`ollama/mypc/override.conf`) keeps the model loaded between runs.
- Each station run starts opencode in a fresh container, which fetches its `@ai-sdk/openai-compatible` provider from npm (about a minute), so `registry.npmjs.org` must be on the egress allowlist alongside the Ollama host (the parked `FACTORY_EGRESS_ALLOW_EXTRA` line in `.env.example`).
- Switching provider: edit `.env`, then `docker compose up -d` (no rebuild needed).

## Important Notes
- Working hours: `FACTORY_WATCH_HOURS=00-24` (whenever mypc is on).
- Stations reach the internet only through the egress proxy allowlist (upstream `containers/egress-proxy/allowlist.txt`).

## Dashboard
- `dashboard` service in `docker-compose.yml`: the read-only factory dashboard at http://127.0.0.1:8787 (mypc only), `restart: unless-stopped` like the watchers, so it comes back at boot.
- Its code is not on main yet (adamsuk/software-factory PR #511). It runs from a git worktree pinned at 04c6973: `git -C ~/Documents/repos/software-factory worktree add --detach ../software-factory-dashboard 04c6973`. After #511 merges, mount `../../software-factory/dashboard` instead and remove the worktree.
- Reuses the watcher image. `dashboard/run.sh` mints a software-factory-line[bot] token with `scripts/gh-app-token.sh`, keeps it on a tmpfs (exec, for the `gh` shim) and refreshes it every 45 minutes. It gets only the variables it needs, not the whole `.env`, and mounts the factory volumes read-only.
- Restart after a code change: `docker compose up -d dashboard`. Logs: `docker compose logs -f dashboard`.

## Auto-merge
Standing approval from adamsuk (2026-12-13, no end date): `auto-merge/auto-merge.sh` runs as the
systemd **user** service `factory-auto-merge` (linked from this directory, starts at login, because the
`gh` login lives in the desktop keyring). Every 5 min it approves and squash-merges, as adamsuk, factory
PRs whose current head sha has **all** of:
- every check run completed success/skipped/neutral (at least one);
- the bot's latest `factory:independent-review` comment for that sha saying PASS (a later ESCALATE/FIX blocks);
  - or, approved by adamsuk 2026-12-14, a PASS on an earlier sha that is an ancestor of the head, when the
    PR's change outside CHANGELOG.md (merge base → sha, patch per file, hunk line numbers ignored) is
    identical at both; so merging main in to fix a CHANGELOG conflict doesn't force a re-review. Any
    other change since the reviewed sha, or a file GitHub gives no patch for, still needs a new review;
- no unresolved review threads, no CHANGES_REQUESTED review, no `factory:blocked` label, not a draft.

BEHIND branches are updated as the bot; DIRTY bot PRs (reviewed or not, since conflicts also stop the factory reviewing them) get main merged in by `stopgaps/merge-main.sh` (CHANGELOG.md conflicts only; any other conflict leaves that head alone). Merges at most one PR per repo per pass. Dependabot PRs (approved by adamsuk 2026-12-14) are merged when all checks are green, nothing is
outstanding and the update is minor/patch only (a `minor-and-patch` group, an action sha-pin bump, or the
same major version, same minor while 0.x); major bumps stay with the maintainer.
- Logs: `journalctl --user -u factory-auto-merge -f`
- Dry run: `DRY_RUN=1 ONCE=1 software-factory/auto-merge/auto-merge.sh`
- Stop: `systemctl --user disable --now factory-auto-merge`

## Stopgaps (remove each when its ticket merges and the watcher image is rebuilt)
Local workarounds in `stopgaps/`, added 2026-12-13:
- **Station image ShellCheck** (adamsuk/software-factory#741), 2026-12-14: the live station image in dind
  (`localhost/factory-station:claude-2.1.322-opencode-1.19.6-gh-2.103.3`) was rebuilt locally with CI's pinned
  ShellCheck 0.11.0 on top, from `/srv/factory/work/sc011/Containerfile`; the previous image is tagged
  `localhost/factory-station:backup-pre-shellcheck-0.11`. Debian's 0.10.0 failed every build's test_command since #694.
  Once #741 merges, rebuild with `scripts/build-station-image.sh station` and drop the backup tag.
- **Bot token expiring mid-cycle** (adamsuk/software-factory#687): the user timer `factory-token-cache-clear.timer`
  (linked from `stopgaps/`) deletes the main and build watchers' cached installation token when it's over 2 min old,
  so each cycle mints a fresh 60-min token. Remove with `systemctl --user disable --now factory-token-cache-clear.timer`.
- **Merge conflicts on sensitive PRs** (#705, #706; parent #684): `stopgaps/merge-main.sh owner/repo PR` (run with the bot `GH_TOKEN`
  exported, as in "Minting the bot token") merges the base branch into a factory PR as software-factory-line[bot].
  CHANGELOG.md conflicts are resolved by `clinsert.py` (adds the branch's new section/lines to main's file) then `fixtop.py` (re-dates that section to today so the file stays newest first and inside the changelog check's date window; `fix-changelog-date.sh owner/repo PR` does just this on an already-merged PR);
  any other conflict aborts. `NOPUSH=1` to check first. The new head gets a fresh independent review.
- **Failed reviews recorded as ESCALATE** (#702–#704; parent #685): when a review output is a usage-limit message, move its
  `ireview*-<repo>_<N>-<sha>*` files out of `/srv/factory/home/factory-watch/state` (inside the watcher) so it re-runs.
- **In-flight cap** (no ticket; local budget): `max_issues_in_flight` in `/srv/factory/home/factory-budget.json` raised
  30 → 45 on 2026-12-13 because 28 PRs sat in review and builds stopped. Backup: `factory-budget.json.bak-20261213`.
  Put it back to 30 once the review queue drains.
- **Usage-limit build failures marked blocked** (#690), **cross-repo issues not closed** (#691), **Dependabot pin
  tests** (#692): fixed by hand on 2026-12-13 (requeue as the bot / close as the bot / bump the pin on the PR branch).

## Onboarding a repo
Done for adamsuk/tessel on 2026-12-13:
1. Maintainer installs the factory GitHub App on the repo (GitHub settings; only they can).
2. `gh factory enrol OWNER/REPO` (gh-factory extension, pinned v0.7.1) applies settings and labels and opens a baseline PR as the maintainer.
3. A bot PR stacked on it adds `.github/factory.yml` (include `intake` in roles, or triage blocks), `AGENTS.md`, a `test` workflow and the `test_command` script.
4. Add the repo to `FACTORY_REPOS` in `.env`, then `docker compose up -d` once no job containers are running in dind.
5. `onboarding/file-tickets.sh SPEC.py OWNER/REPO` (bot `GH_TOKEN` exported, `DRY_RUN=1` to preview) files a plan as one epic per phase with
   `maintainer` / `gated` / `factory:triage` sub-issues; `onboarding/tessel-tickets.py` is the Tessel spec.
