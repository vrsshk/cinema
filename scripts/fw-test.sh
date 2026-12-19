#!/bin/bash
# Демонстрация 4.4: проверка файрвола изнутри контейнеров.
# Для каждой пары «откуда -> куда:порт» пробуем открыть TCP-соединение
# и сравниваем результат с ожидаемым.
source "$(dirname "$0")/lib.sh"

FAILED=0

# Попытка TCP-соединения из контейнера (таймаут 2 с). Код возврата 0 = прошло.
probe() {
  local container=$1 ip=$2 port=$3
  case "$container" in
    edge|catalog|booking|notifier|patroni*)   # образы на Debian: есть bash
      docker exec "cinema-$container" timeout 2 bash -c "exec 3<>/dev/tcp/$ip/$port" 2>/dev/null ;;
    *)                                   # образы на Alpine: есть nc
      docker exec "cinema-$container" nc -z -w 2 "$ip" "$port" 2>/dev/null ;;
  esac
}

# check <ожидание: allow|deny> <откуда> <куда (описание)> <ip> <порт>
check() {
  local expect=$1 from=$2 to=$3 ip=$4 port=$5 actual verdict
  if probe "$from" "$ip" "$port"; then actual=allow; else actual=deny; fi
  if [ "$actual" = "$expect" ]; then verdict="OK"; else verdict="НЕ СОВПАЛО"; FAILED=1; fi
  [ "$actual" = "allow" ] && actual="проходит" || actual="не проходит"
  [ "$expect" = "allow" ] && expect="разрешено" || expect="запрещено"
  row "$from" "$to" "$ip:$port" "$expect" "$actual" "$verdict"
}

# Печать строки таблицы с выравниванием (printf считает байты, а не буквы,
# поэтому для русского текста дополняем пробелами сами)
row() {
  local widths=(10 26 18 11 13 0) i=0 cell
  for cell in "$@"; do
    printf '%s%*s' "$cell" $(( widths[i] > ${#cell} ? widths[i] - ${#cell} : 1 )) ''
    i=$((i + 1))
  done
  echo
}

row "ОТКУДА" "КУДА" "АДРЕС" "ПРАВИЛО" "ФАКТ" "ИТОГ"

title "Разрешённый трафик"
check allow gateway  "edge"                  172.28.2.26 8000
check allow edge     "front"                 172.28.2.20 80
check allow edge     "balance"               172.28.2.25 8080
check allow edge     "booking"               172.28.2.22 8000
check allow booking  "HAProxy (PostgreSQL)"  172.28.3.10 5432
check allow booking  "HAProxy (RabbitMQ)"    172.28.3.10 5672
check allow booking  "Redis"                 172.28.3.14 6379
check allow catalog  "HAProxy (PostgreSQL)"  172.28.3.10 5432
check allow notifier "HAProxy (RabbitMQ)"    172.28.3.10 5672
check allow haproxy  "patroni1"              172.28.3.11 5432
check allow patroni1 "etcd"                  172.28.3.13 2379

title "Запрещённый трафик: между сегментами"
check deny front     "PostgreSQL (patroni1)" 172.28.3.11 5432
check deny front     "HAProxy (PostgreSQL)"  172.28.3.10 5432
check deny gateway   "Redis"                 172.28.3.14 6379
check deny gateway   "PostgreSQL (patroni1)" 172.28.3.11 5432
check deny redis     "booking"               172.28.2.22 8000

title "Запрещённый трафик: внутри одного сегмента"
check deny front     "booking (мимо gateway)" 172.28.2.22 8000
check deny booking   "PostgreSQL мимо HAProxy" 172.28.3.11 5432
check deny catalog   "HAProxy (RabbitMQ)"    172.28.3.10 5672
check deny notifier  "Redis"                 172.28.3.14 6379
check deny catalog   "etcd"                  172.28.3.13 2379
check deny booking   "RabbitMQ мимо HAProxy" 172.28.3.31 5672

title "Счётчики запрещающих правил (pkts растёт после проверок)"
ipt -L CINEMA -n -v | grep -E 'pkts|DROP'

echo
[ "$FAILED" = "0" ] && echo "ИТОГ: все проверки совпали с ожиданием" || { echo "ИТОГ: есть расхождения"; exit 1; }
