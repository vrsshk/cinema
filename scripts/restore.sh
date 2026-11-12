#!/bin/bash
# Восстановление БД из резервной копии.
# По умолчанию берётся самая свежая копия; другую можно указать так:
#   make restore FILE=backups/cinema_20250101_120000.dump
source "$(dirname "$0")/lib.sh"

FILE=${1:-$(ls -t backups/cinema_*.dump 2>/dev/null | head -1)}
if [ -z "$FILE" ] || [ ! -f "$FILE" ]; then
  echo "Резервная копия не найдена. Сначала выполните: make backup"
  exit 1
fi
LEADER=$(pg_leader)

title "Восстановление из $FILE на узел $LEADER"
# --clean --if-exists: сначала удалить существующие таблицы, затем создать заново.
# --single-transaction: либо восстановится всё, либо ничего.
# Восстанавливаем на master; на standby изменения попадут через репликацию.
docker exec -i -u postgres "cinema-$LEADER" \
  pg_restore --clean --if-exists --single-transaction -d "$APP_DB_NAME" < "$FILE"

# Кэш мог запомнить состояние до восстановления — сбрасываем
docker exec cinema-redis redis-cli --no-auth-warning -a "$REDIS_PASSWORD" FLUSHALL >/dev/null

title "Строк в таблицах после восстановления"
psql_on "$LEADER" -f - < scripts/counts.sql
echo "Откройте $BASE_URL — сеансы и билеты снова на месте."
