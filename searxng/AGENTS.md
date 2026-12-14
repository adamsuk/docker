# SearXNG

## Purpose
Self-hosted metasearch engine (aggregates Google, Bing, DuckDuckGo, etc.). Gives Open WebUI models web search, with no API key and no third-party account.

## Host
- **mypc** (192.168.68.95), not `server`. Its only client is Open WebUI on `server`, over the LAN.

## Key Files
- `docker-compose.yml` - the container, published on port 8890.
- `config/settings.yml` - enables the JSON format Open WebUI needs; limiter off (private instance).
- `.env` (untracked) - `SEARXNG_SECRET=<openssl rand -hex 32>`.

## Access
- http://192.168.68.95:8890 (LAN only; no router port forward).
- Open WebUI → Admin → Settings → Web Search: engine `searxng`, query URL `http://192.168.68.95:8890/search?q=<query>`.

## Usage
```bash
cd searxng
echo "SEARXNG_SECRET=$(openssl rand -hex 32)" > .env
docker compose up -d
```

## Important Notes
- Docker-published ports bypass ufw, so 8890 is open to the whole LAN.
- Upstream engines may rate-limit or CAPTCHA a busy instance; disable noisy engines in `settings.yml` if results drop.
- Watchtower auto-updates it (label opt-in) if watchtower runs on this host.
