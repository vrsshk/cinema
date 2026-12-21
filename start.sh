#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root=()
if (( EUID )); then root=(sudo); fi
asroot() { "${root[@]}" "$@"; }
case "${1:-up}" in
  stop) asroot docker compose stop; exit ;;
  up|install) ;;
  *) echo 'bash start.sh [install|up|stop]'; exit 2 ;;
esac
for dep in make openssl curl python3 podman git; do
  command -v "$dep" >/dev/null || missing=1
done
if [[ ${1:-} == install || ${missing:-0} == 1 ]] || ! asroot docker compose version >/dev/null 2>&1 ||
   ! asroot docker buildx version >/dev/null 2>&1; then
  asroot bash scripts/install.sh
fi
version=$(asroot docker compose version --short) || { echo "Для установленного Docker требуется Compose v2.33.1+"; exit 1; }
dpkg --compare-versions "${version#v}" ge 2.33.1 || { echo 'Обновите Docker Compose до 2.33.1 или выше'; exit 1; }
asroot docker buildx version || { echo "Для установленного Docker требуется Buildx"; exit 1; }
if ! asroot docker info >/dev/null 2>&1; then asroot service docker start; fi
asroot docker info >/dev/null
asroot sh -c 'command -v iptables-restore && command -v sysctl' >/dev/null || asroot bash scripts/install.sh
if [[ ${1:-} == install ]]; then exit; fi
chmod +x scripts/*.sh
make env
asroot docker compose config --quiet
asroot make up
asroot make fw-apply || { echo "Не удалось включить файрвол, см. docs/windows.md"; exit 1; }
source .env
echo "Откройте https://localhost:${GATEWAY_PORT:-8443} и нажмите «Регистрация»"
