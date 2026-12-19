#!/bin/bash
source "$(dirname "$0")/lib.sh"
for attempt in {1..12}; do
  if curl --cacert tls/server.crt -fsS -u "admin:$ADMIN_PASSWORD" https://localhost:9090/api/v1/targets |
python3 -c 'import json,sys
targets=json.load(sys.stdin)["data"]["activeTargets"]
for t in targets:
    print(t["labels"]["job"],t["labels"]["instance"],t["health"],t["lastError"])
sys.exit(0 if len(targets) >= 22 and all(t["health"]=="up" for t in targets) else 1)'; then
    break
  fi
  if [[ "$attempt" == 12 ]]; then exit 1; fi
  sleep 5
done
docker exec cinema-elasticsearch curl -fsS 'http://localhost:9200/_cat/indices/cinema-*?h=index,docs.count'
