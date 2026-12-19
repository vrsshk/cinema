#!/bin/bash
set -e
echo "Ожидаем Elasticsearch и вход GELF"
for i in {1..100}; do
  if docker exec cinema-elasticsearch curl -fsS http://localhost:9200/_cluster/health >/dev/null 2>&1 &&
     docker exec cinema-logstash grep -qi ':2FA9 ' /proc/net/udp /proc/net/udp6 2>/dev/null; then
    exit 0
  fi
  sleep 3
done
echo "Проверьте docker compose logs elasticsearch logstash"
exit 1
