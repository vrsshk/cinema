#!/bin/bash
# Демонстрация 5.1: отказ master PostgreSQL и автоматическое переключение.
source "$(dirname "$0")/lib.sh"
EMAIL="failover-db@example.com"

title "1. Состояние до отказа"
OLD=$(pg_leader)
docker exec "cinema-$OLD" patronictl list
echo "Master сейчас: $OLD"

title "2. Покупаем билет до отказа"
python3 scripts/buy.py --base "$BASE_URL" --email "$EMAIL"
BEFORE=$(psql_on "$OLD" -At -c "SELECT count(*) FROM tickets")
echo "Билетов в БД: $BEFORE"

title "3. Аварийно завершаем master: docker kill cinema-$OLD"
T0=$(now)
docker kill "cinema-$OLD" >/dev/null
[ "$OLD" = "patroni1" ] && NEW=patroni2 || NEW=patroni1

echo -n "Ждём, пока $NEW станет master"
until docker exec "cinema-$NEW" curl -s -o /dev/null -f -m 2 localhost:8008/primary; do
  echo -n "."; sleep 0.5
done
T_PROMOTE=$(elapsed "$T0")
echo " готово"

echo -n "Ждём, пока покупка билета снова заработает"
until python3 scripts/buy.py --base "$BASE_URL" --email "$EMAIL" >/tmp/cinema-buy.out 2>&1; do
  echo -n "."; sleep 0.5
done
T_SERVICE=$(elapsed "$T0")
echo " готово"
cat /tmp/cinema-buy.out

title "4. Результат переключения"
docker exec "cinema-$NEW" patronictl list
echo "Новый master: $NEW"
echo "Время до повышения standby до master: $T_PROMOTE с"
echo "Время до первой успешной покупки билета: $T_SERVICE с"

title "5. Ранее купленные билеты на месте"
AFTER=$(psql_on "$NEW" -At -c "SELECT count(*) FROM tickets")
echo "Билетов до отказа: $BEFORE, сейчас: $AFTER (должно быть на 1 больше)"
psql_on "$NEW" -c "SELECT t.id, t.code, b.customer_email, t.issued_at FROM tickets t JOIN bookings b ON b.id = t.booking_id ORDER BY t.id DESC LIMIT 3"

title "6. Возвращаем старый master: docker start cinema-$OLD"
docker start "cinema-$OLD" >/dev/null
echo -n "Ждём, пока $OLD подключится как standby"
until docker exec "cinema-$NEW" patronictl list 2>/dev/null | grep "$OLD" | grep -Eq "(Replica|Sync Standby).*streaming"; do
  echo -n "."; sleep 1
done
echo " готово ($(elapsed "$T0") с от момента отказа)"
docker exec "cinema-$NEW" patronictl list
