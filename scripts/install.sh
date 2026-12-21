#!/bin/bash
set -euo pipefail
source /etc/os-release
case "$ID:$VERSION_CODENAME" in
  debian:bookworm|ubuntu:jammy|ubuntu:noble) ;;
  *) echo "Для автоустановки нужна Debian 12 или Ubuntu 22.04/24.04"; exit 1 ;;
esac
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends git ca-certificates curl make python3 openssl iptables kmod procps sudo podman
for pkg in netavark catatonit; do
  if apt-cache show "$pkg" >/dev/null 2>&1; then apt-get install -y "$pkg"; fi
done
if ! command -v docker >/dev/null; then
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/cinema-docker.asc
  chmod 644 /etc/apt/keyrings/cinema-docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/cinema-docker.asc] https://download.docker.com/linux/$ID $VERSION_CODENAME stable" >/etc/apt/sources.list.d/cinema-docker.list
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-buildx-plugin
fi
