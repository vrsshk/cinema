#!/bin/bash
# Ждёт, пока стек полностью поднимется: БД создана, брокер собрался в кластер,
# сервисы отвечают через gateway.
source "$(dirname "$0")/lib.sh"

echo -n "Ожидание готовности стека"
for i in $(seq 1 90); do
  if curl -sf -m 3 "$BASE_URL/api/catalog/sessions" >/dev/null \
     && curl -sf -m 3 "$BASE_URL/api/booking/sessions/1/seats" >/dev/null \
     && [ "$(docker exec cinema-rabbit1 rabbitmqctl -q cluster_status --formatter json 2>/dev/null \
            | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["running_nodes"]))' 2>/dev/null)" = "3" ] \
     && docker exec cinema-patroni1 patronictl list 2>/dev/null | grep -q streaming; then
    echo " готово"
    echo "Откройте в браузере: $BASE_URL"
    exit 0
  fi
  echo -n "."
  sleep 2
done
echo
echo "Стек не поднялся за 3 минуты. Смотрите: make status, make logs"
exit 1
