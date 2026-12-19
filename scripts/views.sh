#!/bin/bash
source "$(dirname "$0")/lib.sh"
kibana() {
  curl -fsS --cacert tls/server.crt -u "admin:$ADMIN_PASSWORD" -H 'kbn-xsrf: cinema' -H 'Content-Type: application/json' "https://localhost:5601/api/$1" "${@:2}"
}
for i in {1..90}; do
  if kibana status 2>/dev/null | grep -q '"level":"available"'; then
    for name in container notification; do
      if ! kibana "data_views/data_view/cinema-$name" >/dev/null 2>&1; then
        kibana data_views/data_view -d "{\"data_view\":{\"id\":\"cinema-$name\",\"title\":\"cinema-$name-*\",\"timeFieldName\":\"@timestamp\",\"allowNoIndex\":true}}" >/dev/null
      fi
    done
    echo "Kibana: журналы и оповещения готовы"
    exit 0
  fi
  sleep 3
done
echo "Kibana не готова, проверьте docker compose logs kibana"
exit 1
