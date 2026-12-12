# Ollama

Two setups live here:
- **`server`**: the Docker Compose stack below (`docker-compose.yml`, port 7869).
- **`mypc`**: native systemd Ollama on the GPU box, served to the LAN — see `mypc/` and the section at the end.

## Purpose
Local LLM inference server. Runs large language models locally for AI tasks.

## Key Files
- `/media/BigSlave/Sandbox/ollama` → `/root/.ollama` (model storage)
- Custom app in `./src/` (FastAPI wrapper)

## Access
- Port: 7869 (API), 8000 (custom app), 5678 (debug)
- URL: http://server:7869

## Dependencies
- Open WebUI (chat interface)

## Important Notes
- `OLLAMA_KEEP_ALIVE=24h` keeps models loaded
- Models stored on BigSlave drive (large storage)
- Custom FastAPI app in `./src/` with hot reload
- Uses `ollama-docker` network for internal communication
- `pull_policy: always` ensures latest Ollama image

## mypc (native, GPU)
- Host: mypc, GTX 1070 8 GB, LAN 192.168.68.95. Runs Ollama under systemd, not Docker (GPU works without the NVIDIA container toolkit).
- API: http://192.168.68.95:11434 (OpenAI-compatible at `/v1`). ufw allows 11434 from 192.168.68.0/22 only.
- `mypc/override.conf` — systemd drop-in (LAN bind, 20k context, flash attention, q8 KV cache, one model loaded at a time).
- `mypc/models.txt` — models to keep pulled.
- `mypc/install.sh` — `sudo ./install.sh`: install/upgrade Ollama, apply override, firewall, pull models. Idempotent; re-run after editing either file (`SKIP_UPGRADE=1` keeps the version).
- `mypc/install-docker.sh` — Docker engine + compose + buildx for this host (used by `software-factory/`).
- `mypc/no-sleep.sh` — `sudo ./no-sleep.sh`: masks the systemd sleep targets so mypc never suspends (a suspend freezes Ollama and the factory). `--undo` allows sleep again.
- Consumers: Open WebUI on `server` (extra Ollama connection), the software-factory watcher (planned, via opencode), opencode on other machines.
