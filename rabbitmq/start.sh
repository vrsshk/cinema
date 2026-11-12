#!/bin/sh
# Узлы объединяются в кластер, только если у них одинаковый Erlang cookie.
# Берём его из переменной окружения (из .env), а не храним в образе.
printf '%s' "$ERLANG_COOKIE" > /var/lib/rabbitmq/.erlang.cookie
chown rabbitmq:rabbitmq /var/lib/rabbitmq/.erlang.cookie
chmod 600 /var/lib/rabbitmq/.erlang.cookie

exec docker-entrypoint.sh rabbitmq-server
