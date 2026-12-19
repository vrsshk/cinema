#!/bin/bash
source "$(dirname "$0")/lib.sh"
probe() {
  local expected=$1 actual
  shift
  actual=$(curl --cacert tls/server.crt -sS -o /dev/null -w '%{http_code}' "$@")
  echo "ожидается $expected, получили $actual"
  test "$actual" = "$expected"
}
probe 405 -X PUT "$BASE_URL/hello"
probe 415 -X POST -H 'Content-Type: text/plain' "$BASE_URL/api/booking/bookings"
probe 403 "$BASE_URL/unknown"
for i in {1..7}; do probe 200 "$BASE_URL/hello"; done
probe 429 "$BASE_URL/hello"
