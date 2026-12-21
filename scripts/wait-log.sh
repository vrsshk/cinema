#!/bin/bash
set -euo pipefail
echo 'Ожидаем доставку GELF через Logstash в Elasticsearch'
# Открытый UDP-порт ещё не гарантирует, что Logstash уже пишет в индекс.
marker="cinemaready$(date +%s%N)"
for i in {1..100}; do
  if docker exec cinema-elasticsearch curl -fsS http://localhost:9200/_cluster/health >/dev/null 2>&1 &&
     docker exec cinema-logstash grep -qi ':2FA9 ' /proc/net/udp /proc/net/udp6 2>/dev/null; then
    python3 - "$marker" <<'PY'
import json
import socket
import sys
probe = dict(version="1.1", host="localhost", short_message=sys.argv[1], _tag="startup-probe")
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    sock.sendto(json.dumps(probe).encode(), ("127.0.0.1", 12201))
PY
    sleep 3
    if docker exec cinema-elasticsearch curl -fsS \
       "http://localhost:9200/cinema-container-*/_count?q=message:$marker" 2>/dev/null |
       python3 -c 'import json,sys;sys.exit(0 if json.load(sys.stdin)["count"] else 1)' 2>/dev/null; then
      echo "GELF готов"
      exit 0
    fi
  else
    sleep 3
  fi
done
echo "Проверьте docker compose logs elasticsearch logstash"
exit 1
