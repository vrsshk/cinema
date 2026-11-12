#!/bin/bash
# Демонстрация 4.5, часть 2: возвращаем правило booking -> БД.
source "$(dirname "$0")/lib.sh"

title "1. Возвращаем правило: booking -> haproxy:5432 (PostgreSQL)"
if ipt -C DOCKER-USER "${BOOKING_DB_RULE[@]}" 2>/dev/null; then
  echo "Правило уже на месте"
else
  # Вставляем в начало цепочки: главное — раньше запрещающих правил
  ipt -I DOCKER-USER 2 "${BOOKING_DB_RULE[@]}"
fi
ipt -L DOCKER-USER -n --line-numbers | grep -E 'num|booking'

title "2. Покупаем билет (должно работать)"
python3 scripts/buy.py --base "$BASE_URL" --email "firewall@example.com"
