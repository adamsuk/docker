#!/usr/bin/env bash
# Docker engine + compose v2 + buildx on mypc, from Ubuntu's own packages.
# buildx is needed by software-factory (its proxy image uses COPY --chmod).
#   sudo ./install-docker.sh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
user="${SUDO_USER:-}"

apt-get update
apt-get install -y docker.io docker-compose-v2 docker-buildx

# Start at boot, so restart: unless-stopped containers come back after a reboot.
systemctl enable --now containerd docker

if [[ -n "$user" ]] && ! id -nG "$user" | grep -qw docker; then
  usermod -aG docker "$user"
  echo "==> added $user to the docker group: log out and back in (or run 'newgrp docker')"
fi

docker version --format 'docker {{.Server.Version}}'
docker compose version
docker buildx version
