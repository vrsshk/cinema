#!/bin/bash
# Общие функции для скриптов демонстраций. Подключается через `source`.
set -e
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Настройки (пароли, порт) из .env
set -a; source .env; set +a
BASE_URL="https://localhost:${GATEWAY_PORT:-8443}"

title() { echo; echo "=== $* ==="; }

# Выполнить команду с правами root.
# По умолчанию через sudo (спросит пароль). Если задать FW_VIA_DOCKER=1,
# команда выполняется в привилегированном контейнере в сетевом пространстве
# хоста — это работает без sudo, так как пользователь входит в группу docker.
root_run() {
  if [ "${FW_VIA_DOCKER:-0}" = "1" ]; then
    docker image inspect cinema-fwtool >/dev/null 2>&1 \
      || docker build -q -t cinema-fwtool firewall/fwtool >/dev/null
    docker run --rm -i --privileged --net=host -v /lib/modules:/lib/modules:ro cinema-fwtool "$@"
  else
    sudo "$@"
  fi
}

ipt() { root_run iptables "$@"; }

# psql от имени суперпользователя на указанном узле PostgreSQL
# (внутри контейнера, через локальный сокет — пароль не нужен)
psql_on() {
  local node=$1; shift
  docker exec -i -u postgres "cinema-$node" psql -q -d "$APP_DB_NAME" "$@"
}

# Имя текущего master PostgreSQL (patroni1 или patroni2); пусто, если лидера нет
pg_leader() {
  local n
  for n in patroni1 patroni2; do
    if docker exec "cinema-$n" curl -s -o /dev/null -f -m 2 localhost:8008/primary 2>/dev/null; then
      echo "$n"; return
    fi
  done
}

# Любой работающий узел RabbitMQ (для запуска rabbitmqctl)
mq_alive_node() {
  local n
  for n in rabbit1 rabbit2 rabbit3; do
    if docker exec "cinema-$n" rabbitmqctl -q ping >/dev/null 2>&1; then
      echo "$n"; return
    fi
  done
}

# Узел-лидер quorum-очереди booking_events (rabbit1..3)
mq_leader() {
  docker exec "cinema-$(mq_alive_node)" rabbitmqctl -q list_queues name leader 2>/dev/null \
    | awk '$1 == "booking_events" { sub("rabbit@", "", $2); print $2 }'
}

# Текущее время в секундах с долями (для замера времени переключения)
now() { date +%s.%N; }
elapsed() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }'; }

# Правило файрвола, которое удаляется и возвращается в демонстрации 4.5
BOOKING_DB_RULE=(-s 172.28.3.22 -d 172.28.3.10 -p tcp --dport 5432
                 -m comment --comment "booking -> haproxy (PostgreSQL)" -j ACCEPT)
