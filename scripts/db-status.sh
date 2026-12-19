#!/bin/bash
# Состояние кластера PostgreSQL: кто master, кто standby.
source "$(dirname "$0")/lib.sh"

title "Кластер Patroni"
for n in patroni1 patroni2; do
  if docker exec "cinema-$n" patronictl list 2>/dev/null; then break; fi
done

title "Текущий master"
echo "$(pg_leader)"

title "HAProxy: куда идут запросы на 5432 (UP — только master)"
docker exec cinema-haproxy wget -qO- 'http://127.0.0.1:7000/;csv' | awk -F, '$1 == "postgres" && $2 != "FRONTEND" && $2 != "BACKEND" { print $2 ": " $18 }'
