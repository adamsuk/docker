# SearXNG

## Purpose
Self-hosted metasearch engine (aggregates Google, Bing, DuckDuckGo, etc.). Gives Open WebUI models web search, with no API key and no third-party account.

## Key Files
- `docker-compose.yml` - the container; joins Open WebUI's network, no host port.
- `config/settings.yml` - enables the JSON format Open WebUI needs; limiter off (private instance).
- `.env` (untracked) - `SEARXNG_SECRET=<openssl rand -hex 32>`.

## Access
- No host port. Reachable only from Open WebUI at `http://searxng:8080`.
- Open WebUI → Admin → Settings → Web Search: engine `searxng`, query URL `http://searxng:8080/search?q=<query>`.

## Dependencies
- Open WebUI must be up first: its network `open-webui_openui-docker` is external here.

## Usage
```bash
cd searxng
echo "SEARXNG_SECRET=$(openssl rand -hex 32)" > .env
docker compose up -d
```

## Important Notes
- Upstream engines may rate-limit or CAPTCHA a busy instance; disable noisy engines in `settings.yml` if results drop.
- Watchtower auto-updates it (label opt-in).
