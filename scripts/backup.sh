#!/bin/bash
# Резервная копия БД: полный логический дамп (pg_dump) в каталог backups/.
source "$(dirname "$0")/lib.sh"
umask 077
mkdir -p backups
KEEP_DAYS=7   # срок хранения ежедневных копий

LEADER=$(pg_leader)
FILE="backups/cinema_$(date +%Y%m%d_%H%M%S).dump"

title "Бэкап базы $APP_DB_NAME с узла $LEADER"
# -Fc: сжатый формат pg_dump, из него можно восстановить и всю базу, и одну таблицу
docker exec -u postgres "cinema-$LEADER" pg_dump -Fc -d "$APP_DB_NAME" > "$FILE"

# Проверяем, что копия читается: печатаем список таблиц в ней
docker exec -i -u postgres "cinema-$LEADER" pg_restore --list < "$FILE" | grep "TABLE DATA" | awk '{ print "  таблица:", $7 }'
echo "Готово: $FILE ($(du -h "$FILE" | cut -f1))"

# Ротация: удаляем копии старше срока хранения
find backups -name 'cinema_*.dump' -mtime +$KEEP_DAYS -print -delete | sed 's/^/Удалена старая копия: /'

title "Строк в таблицах на момент бэкапа"
psql_on "$LEADER" -f - < scripts/counts.sql
