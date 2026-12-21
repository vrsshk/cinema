#!/bin/bash
# Демонстрация 3.3: чтение через кэш (cache miss -> cache hit) и TTL брони.
source "$(dirname "$0")/lib.sh"
redis() { docker exec cinema-redis redis-cli --no-auth-warning -a "$REDIS_PASSWORD" "$@"; }

title "1. Удаляем ключ кэша списка сеансов"
redis DEL catalog:sessions

title "2. Два запроса списка сеансов подряд"
counter() { redis INFO stats | tr -d '\r' | awk -F: -v key="keyspace_$1" '$1==key {print $2}'; }
before=$(counter misses)
curl -fS --cacert tls/server.crt -s -o /dev/null -w "первый запрос:  HTTP %{http_code}, %{time_total} с\n" "$BASE_URL/api/catalog/sessions"
test "$(counter misses)" -gt "$before"
test "$(redis EXISTS catalog:sessions)" = 1
echo "cache miss — ключ создан"
before=$(counter hits)

curl -fS --cacert tls/server.crt -s -o /dev/null -w "второй запрос:  HTTP %{http_code}, %{time_total} с\n" "$BASE_URL/api/catalog/sessions"

test "$(counter hits)" -gt "$before"
echo "cache hit — счётчик попаданий Redis увеличился"

title "3. Свежие записи каталога"
docker compose logs --since 20s catalog catalog2 2>&1 | grep "cache" | tail -2 | grep . || echo "Смотрите журналы обеих реплик в Kibana"

title "4. Ключи в Redis и оставшееся время жизни (TTL, секунды)"
for key in $(redis KEYS '*'); do
  echo "$key  TTL=$(redis TTL "$key")"
done
echo "(catalog:sessions — кэш сеансов, booking:seats:N — кэш схемы мест,"
echo " hold:сеанс:ряд:место — временная бронь, TTL до $HOLD_TTL_SECONDS с)"
