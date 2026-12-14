#!/usr/bin/env bash
# Keep mypc awake: it serves Ollama to the LAN and runs the software-factory
# watcher around the clock, and a suspend freezes both.
# Masks systemd's sleep targets, so nothing (idle timer, lid, power button,
# a menu click) can suspend or hibernate the box. Idempotent.
#   sudo ./no-sleep.sh          # block sleep
#   sudo ./no-sleep.sh --undo   # allow it again
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
targets=(sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target)

if [[ ${1:-} == --undo ]]; then
  systemctl unmask "${targets[@]}"
else
  systemctl mask "${targets[@]}"
fi

for t in "${targets[@]}"; do
  printf '%-32s %s\n' "$t" "$(systemctl is-enabled "$t" 2>/dev/null || true)"
done
