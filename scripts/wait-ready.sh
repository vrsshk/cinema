#!/bin/bash
# Ждёт, пока стек полностью поднимется: БД создана, брокер собрался в кластер,
# сервисы отвечают через gateway.
source "$(dirname "$0")/lib.sh"

echo -n "Ожидание готовности стека"
for i in $(seq 1 120); do
  if docker exec cinema-edge python -c "import urllib.request as u;u.urlopen('http://balance:8080/sessions',timeout=3)"  >/dev/null 2>&1 \
     && docker exec cinema-edge python -c "import urllib.request as u;u.urlopen('http://booking:8000/sessions/1/seats',timeout=3)"  >/dev/null 2>&1 \
     && [ "$(docker exec cinema-rabbit1 rabbitmqctl -q cluster_status --formatter json 2>/dev/null \
            | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["running_nodes"]))' 2>/dev/null)" = "3" ] \
     && docker exec cinema-patroni1 patronictl list 2>/dev/null | grep -q streaming; then
    docker exec -i -u postgres "cinema-$(pg_leader)" psql -v ON_ERROR_STOP=1 -d "$APP_DB_NAME" -c "SET ROLE $APP_DB_USER" -f /db/accounts.sql
    docker exec -i -u postgres -e METRICS_PASSWORD "cinema-$(pg_leader)" psql -v ON_ERROR_STOP=1 -d "$APP_DB_NAME" -f /db/monitor.sql
    bash scripts/queue-ready.sh --repair
    # Проверим сертификат без расхода одного из десяти запросов пользователя.
    timeout 10 openssl s_client -connect "localhost:${GATEWAY_PORT:-8443}" -servername localhost \
      -verify_hostname localhost -verify_return_error -CAfile tls/server.crt -brief </dev/null
    echo " готово"
    echo "Откройте в браузере: $BASE_URL"
    exit 0
  fi
  echo -n "."
  sleep 2
done
echo
echo "Стек не поднялся за 120 попыток. Смотрите: make status, make logs"
exit 1
