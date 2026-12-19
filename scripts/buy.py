#!/usr/bin/env python3
"""Покупка одного билета из внутренней сети для проверки HA без публичного ограничения WAF.

Шаги: найти свободное место -> забронировать -> оплатить -> дождаться билета.
Используется в демонстрациях (файрвол, failover). Только стандартная библиотека.

Код возврата: 0 — билет куплен, 1 — ошибка (её текст печатается).
"""
import argparse, os, base64
import json
import sys
import time
import urllib.error
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument("--no-ticket", action="store_true", help="не ждать выдачи билета")
args = parser.parse_args()
args.email = "admin@cinema.local"
auth = base64.b64encode((args.email + ":" + os.environ["ADMIN_PASSWORD"]).encode()).decode()


def api(method, path, body=None):
    """HTTP-запрос к gateway; возвращает разобранный JSON или завершает скрипт с ошибкой."""
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(path.replace("/api/catalog/", "http://balance:8080/").replace("/api/booking/", "http://booking:8000/"), data=data, method=method,
                                 headers={"Content-Type": "application/json", **({"Authorization":"Basic " + auth} if "/api/booking/" in path else {})})
    try:
        with urllib.request.urlopen(req, timeout=45) as resp:
            return json.loads(resp.read())
    except urllib.error.HTTPError as exc:
        text = exc.read().decode(errors="replace")
        try:
            text = json.loads(text)["detail"]
        except Exception:
            text = text.strip().splitlines()[0] if text.strip() else ""
        print(f"ОШИБКА: {method} {path} -> HTTP {exc.code}: {text}")
        sys.exit(1)
    except Exception as exc:
        print(f"ОШИБКА: {method} {path} -> {exc}")
        sys.exit(1)


# 1. Ищем сеанс со свободным местом
target = None
for session in api("GET", "/api/catalog/sessions"):
    seats = api("GET", f"/api/booking/sessions/{session['id']}/seats")
    taken = {(t["row"], t["seat"]) for t in seats["taken"]}
    free = [(r, s) for r in range(1, seats["rows"] + 1)
            for s in range(1, seats["seats_per_row"] + 1) if (r, s) not in taken]
    if free:
        target = (session, free[0])
        break
if target is None:
    print("ОШИБКА: свободных мест нет ни на одном сеансе")
    sys.exit(1)
session, (row, seat) = target

# 2. Бронь
booking = api("POST", "/api/booking/bookings", {
    "session_id": session["id"], "row": row, "seat": seat,
    "customer_name": "Демо Покупатель", "customer_email": args.email,
})

# 3. Оплата
api("POST", f"/api/booking/bookings/{booking['id']}/pay")
print(f"OK: бронь {booking['id']} оплачена — «{session['movie']}», ряд {row}, место {seat}")

# 4. Ждём, пока notifier выдаст билет
if not args.no_ticket:
    for _ in range(40):
        mine = api("GET", "/api/booking/bookings")
        code = next((b["ticket_code"] for b in mine if b["id"] == booking["id"]), None)
        if code:
            print(f"OK: билет выдан, код {code}")
            sys.exit(0)
        time.sleep(0.5)
    print("ОШИБКА: билет не выдан за 20 секунд")
    sys.exit(1)
