#!/bin/bash
# Демонстрация 4.5, часть 2: возвращаем правило booking -> БД.
source "$(dirname "$0")/lib.sh"

title "1. Возвращаем правило: booking -> haproxy:5432 (PostgreSQL)"
if ipt -C CINEMA "${BOOKING_DB_RULE[@]}" 2>/dev/null; then
  echo "Правило уже на месте"
else
  # Восстанавливаем исходное место правила в таблице README.
  ipt -I CINEMA 9 "${BOOKING_DB_RULE[@]}"
fi
ipt -L CINEMA -n --line-numbers | grep -E 'num|booking'

title "2. Покупаем билет (должно работать)"
docker exec -e ADMIN_PASSWORD cinema-edge python /scripts/buy.py
