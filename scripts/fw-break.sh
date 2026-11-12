#!/bin/bash
# Демонстрация 4.5, часть 1: удаляем легитимное правило booking -> БД.
# После этого покупка билета завершается ошибкой.
source "$(dirname "$0")/lib.sh"

title "1. Удаляем правило: booking -> haproxy:5432 (PostgreSQL)"
ipt -D DOCKER-USER "${BOOKING_DB_RULE[@]}"
ipt -L DOCKER-USER -n --line-numbers | grep -E 'num|booking' || true

title "2. Пробуем купить билет (ожидается ошибка)"
python3 scripts/buy.py --base "$BASE_URL" --email "firewall@example.com" || true

title "3. Ошибка в логе сервиса booking"
docker logs --since 30s cinema-booking 2>&1 | grep -i "ошибка БД" | tail -3

echo
echo "Откройте $BASE_URL и попробуйте забронировать место — на странице будет та же ошибка."
echo "Вернуть правило: make fw-restore"
