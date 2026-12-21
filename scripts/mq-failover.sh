#!/bin/bash
# Демонстрация 5.2: отказ узла-лидера очереди RabbitMQ.
# Во время отказа продолжаем покупать билеты и проверяем, что на каждую
# оплату выдан билет — то есть ни одно сообщение не потеряно.
source "$(dirname "$0")/lib.sh"
COUNT=8   # сколько билетов купить за время демонстрации

title "1. Состояние до отказа"
bash scripts/queue-ready.sh
OLD=$(mq_leader)
[[ $OLD =~ ^rabbit[123]$ ]] || exit 1
docker exec "cinema-$OLD" rabbitmqctl -q list_queues name type leader members online
echo "Лидер очереди booking_events: $OLD"
LEADER_PG=$(pg_leader)
BEFORE=$(psql_on "$LEADER_PG" -At -c "SELECT count(*) FROM tickets")
echo "Билетов в БД до начала: $BEFORE"

title "2. Покупаем $COUNT билетов, после второго убиваем лидера: docker kill cinema-$OLD"
PAID=0
for i in $(seq 1 $COUNT); do
  if [ "$i" = "3" ]; then
    T0=$(now)
    trap 'docker start "cinema-$OLD" >/dev/null 2>&1 || true' EXIT
    docker kill "cinema-$OLD" >/dev/null
    echo ">>> узел $OLD аварийно завершён"
  fi
  T_BUY=$(now)
  if docker exec -e ADMIN_PASSWORD cinema-edge python /scripts/buy.py --no-ticket; then
    PAID=$((PAID + 1))
  fi
  if [ "$i" = "3" ]; then
    echo ">>> первая покупка после отказа заняла $(elapsed "$T_BUY") с"
  fi
done

title "3. Новый лидер очереди"
NEW=$(mq_leader)
echo "Лидер был: $OLD, стал: $NEW"
[[ $NEW =~ ^rabbit[123]$ && $NEW != "$OLD" ]] || { echo "Переключение не подтверждено"; exit 1; }
docker exec "cinema-$(mq_alive_node)" rabbitmqctl -q list_queues name type leader members online messages

title "4. Сообщения не потеряны"
sleep 3   # даём notifier обработать последние события
AFTER=$(psql_on "$LEADER_PG" -At -c "SELECT count(*) FROM tickets")
echo "Успешных оплат: $PAID из $COUNT"
echo "Новых билетов:  $((AFTER - BEFORE)) (должно совпадать с числом оплат)"
[ "$PAID" = "$COUNT" ] && [ "$((AFTER - BEFORE))" = "$PAID" ] && echo "РЕЗУЛЬТАТ: потерь нет" || { echo "РЕЗУЛЬТАТ: ЕСТЬ РАСХОЖДЕНИЕ"; exit 1; }

title "5. Возвращаем узел: docker start cinema-$OLD"
docker start "cinema-$OLD" >/dev/null
trap - EXIT
echo -n "Ждём, пока $OLD вернётся в кластер и догонит очередь"
until docker exec "cinema-$NEW" rabbitmqctl -q list_queues name online 2>/dev/null \
        | grep booking_events | grep -q "rabbit@$OLD"; do
  echo -n "."; sleep 1
done
echo " готово ($(elapsed "$T0") с от момента отказа)"
docker exec "cinema-$NEW" rabbitmqctl -q list_queues name type leader members online
