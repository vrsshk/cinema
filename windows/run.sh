#!/bin/bash
set -euo pipefail
if ! grep -qi 'WSL2' /proc/sys/kernel/osrelease; then
  echo 'Нужна WSL2. Проверьте wsl -l -v и docs/windows.md'; exit 1
fi
dest="$HOME/.local/share/cinema-dev"
case "$1" in
  shell) cd "$dest"; exec bash -i ;;
  stop) cd "$dest"; exec bash start.sh stop ;;
  up) ;;
  *) exit 2 ;;
esac
mkdir -p "$dest"
# Копируем только исходники. Данные и секреты остаются на Linux-разделе.
tar --exclude=monitor/auth --exclude=__pycache__ --exclude='*.pyc' -cf - \
  .env.example Makefile start.sh docker-compose.yml db firewall front gateway haproxy monitor patroni rabbitmq scripts services |
  tar --no-same-owner --no-same-permissions -xf - -C "$dest"
cd "$dest"
mkdir -p backups
chmod +x scripts/*.sh
exec bash start.sh
