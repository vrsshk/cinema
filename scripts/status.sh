#!/bin/bash
# Общее состояние стека: контейнеры, заглушки /hello, память.
source "$(dirname "$0")/lib.sh"

title "Контейнеры"
docker compose ps --format 'table {{.Name}}\t{{.Status}}'

title "Заглушки /hello (через gateway)"
for path in /hello /front/hello /api/catalog/hello /api/booking/hello /api/notifier/hello; do
  printf '%-22s ' "$path"
  curl --cacert tls/server.crt -s -m 5 "$BASE_URL$path" || printf 'НЕ ОТВЕЧАЕТ'
  echo
done

title "Память: использование / лимит"
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}' $(docker compose ps -q)
