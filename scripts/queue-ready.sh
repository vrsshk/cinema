#!/bin/bash
# Наличие трёх узлов в кластере ещё не гарантирует три реплики очереди.
set -euo pipefail
inspect_queue() {
  docker exec cinema-rabbit1 rabbitmqctl -q list_queues name type members online \
    --formatter json --timeout 8 | python3 -c '
import json, sys
expected = {"rabbit@rabbit1", "rabbit@rabbit2", "rabbit@rabbit3"}
queue = next((q for q in json.load(sys.stdin) if q["name"] == "booking_events"), None)
if not queue or queue["type"] != "quorum":
    sys.exit(1)
missing = expected - set(queue["members"])
if not missing and not expected.issubset(queue["online"]):
    sys.exit(1)
print(" ".join(sorted(missing)))'
}
for attempt in {1..20}; do
  if missing=$(inspect_queue); then
    if [[ -z "$missing" ]]; then
      echo 'booking_events: все три реплики quorum-очереди в сети'
      exit 0
    fi
    if [[ ${1:-} == --repair ]]; then
      for node in $missing; do
        docker exec cinema-rabbit1 rabbitmq-queues add_member booking_events "$node" \
          --membership voter --timeout 30
      done
    fi
  fi
  sleep 2
done
echo 'Проверьте sudo make mq-status. Не готовы три реплики booking_events.' >&2
exit 1
