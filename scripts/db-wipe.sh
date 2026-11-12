#!/bin/bash
# Демонстрация 5.3: «авария» — удаляем все данные приложения.
source "$(dirname "$0")/lib.sh"
LEADER=$(pg_leader)

title "Удаляем все данные (TRUNCATE) на узле $LEADER"
psql_on "$LEADER" -c "TRUNCATE tickets, bookings, sessions, halls, movies CASCADE"
# Сбрасываем кэш, чтобы страница показала реальное (пустое) состояние
docker exec cinema-redis redis-cli --no-auth-warning -a "$REDIS_PASSWORD" FLUSHALL >/dev/null

title "Строк в таблицах после удаления"
psql_on "$LEADER" -f - < scripts/counts.sql
echo "Откройте $BASE_URL — список сеансов пуст. Восстановить: make restore"
