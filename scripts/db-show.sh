#!/bin/bash
# Последние строки таблиц bookings и tickets (для демонстраций 3.1 и 3.4).
source "$(dirname "$0")/lib.sh"
LEADER=$(pg_leader)

title "bookings (последние 5)"
psql_on "$LEADER" -c "SELECT id, session_id, row_num, seat_num, customer_email, status, created_at::time(0), paid_at::time(0) FROM bookings ORDER BY id DESC LIMIT 5"
title "tickets (последние 5)"
psql_on "$LEADER" -c "SELECT id, booking_id, code, issued_at::time(0) FROM tickets ORDER BY id DESC LIMIT 5"
