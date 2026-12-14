#!/usr/bin/env bash
# Native (systemd) Ollama on mypc, served to the LAN. Idempotent: safe to re-run.
#   sudo ./install.sh            install/upgrade, apply override, firewall, pull models
#   sudo SKIP_UPGRADE=1 ./install.sh   keep the installed Ollama version
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LAN_SUBNET="${LAN_SUBNET:-192.168.68.0/22}"
PORT=11434

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }

if [[ -z "${SKIP_UPGRADE:-}" ]] || ! command -v ollama >/dev/null; then
  echo "==> installing/upgrading Ollama"
  curl -fsSL https://ollama.com/install.sh | sh
fi

echo "==> applying systemd override"
install -D -m 0644 "$here/override.conf" /etc/systemd/system/ollama.service.d/override.conf
systemctl daemon-reload
systemctl enable ollama >/dev/null
systemctl restart ollama

echo "==> waiting for the API"
for _ in $(seq 1 30); do
  curl -fsS "http://127.0.0.1:$PORT/api/version" >/dev/null 2>&1 && break
  sleep 1
done
curl -fsS "http://127.0.0.1:$PORT/api/version"; echo

if ufw status | grep -q '^Status: active'; then
  echo "==> ufw: allowing $PORT/tcp from $LAN_SUBNET"
  ufw allow from "$LAN_SUBNET" to any port "$PORT" proto tcp comment 'ollama LAN'
else
  echo "==> ufw inactive: port $PORT is open to anything that can reach this host"
fi

echo "==> pulling models"
grep -v '^\s*#' "$here/models.txt" | awk 'NF{print $1}' | while read -r model; do
  echo "--- $model"
  OLLAMA_HOST="127.0.0.1:$PORT" ollama pull "$model"
done

echo "==> done. LAN URL: http://$(hostname -I | awk '{print $1}'):$PORT"
