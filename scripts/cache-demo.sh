#!/bin/bash
# Демонстрация 3.3: чтение через кэш (cache miss -> cache hit) и TTL брони.
source "$(dirname "$0")/lib.sh"
redis() { docker exec cinema-redis redis-cli --no-auth-warning -a "$REDIS_PASSWORD" "$@"; }

title "1. Удаляем ключ кэша списка сеансов"
redis DEL catalog:sessions

title "2. Два запроса списка сеансов подряд"
curl --cacert tls/server.crt -s -o /dev/null -w "первый запрос:  HTTP %{http_code}, %{time_total} с\n" "$BASE_URL/api/catalog/sessions"
curl --cacert tls/server.crt -s -o /dev/null -w "второй запрос:  HTTP %{http_code}, %{time_total} с\n" "$BASE_URL/api/catalog/sessions"

title "3. Лог catalog: первый запрос — miss (читали БД), второй — hit (из Redis)"
docker compose logs --since 20s catalog catalog2 2>&1 | grep "cache" | tail -2

title "4. Ключи в Redis и оставшееся время жизни (TTL, секунды)"
for key in $(redis KEYS '*'); do
  echo "$key  TTL=$(redis TTL "$key")"
done
echo "(catalog:sessions — кэш сеансов, booking:seats:N — кэш схемы мест,"
echo " hold:сеанс:ряд:место — временная бронь, TTL до $HOLD_TTL_SECONDS с)"
