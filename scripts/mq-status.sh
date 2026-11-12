#!/bin/bash
# Состояние кластера RabbitMQ и quorum-очереди booking_events.
source "$(dirname "$0")/lib.sh"
NODE=$(mq_alive_node)

title "Узлы кластера RabbitMQ (запрос через $NODE)"
docker exec "cinema-$NODE" rabbitmqctl -q cluster_status --formatter json \
  | python3 -c '
import json, sys
s = json.load(sys.stdin)
for n in s["disk_nodes"]:
    print(n, "- работает" if n in s["running_nodes"] else "- НЕ РАБОТАЕТ")'

title "Очередь booking_events"
docker exec "cinema-$NODE" rabbitmqctl -q list_queues name type leader members online messages

echo
echo "Management UI: http://localhost:15672 (логин и пароль — RABBITMQ_USER / RABBITMQ_PASSWORD из .env)"
