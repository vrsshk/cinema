"""Сервис booking: схема мест, бронь, оплата (заглушка), отмена, мои билеты.

Правила:
  * Бронь — это строка в таблице bookings (status = reserved) плюс ключ
    hold:... в Redis с TTL 10 минут. Пока ключ жив, место занято.
    Когда ключ истёк, неоплаченная бронь удаляется из БД.
  * Чтение схемы мест идёт через кэш Redis (cache hit / cache miss).
  * Запись всегда в таком порядке:
        БД -> инвалидация кэша -> публикация события в RabbitMQ.
"""
import json
import logging
import os
import time

import pika
import psycopg
import redis
from fastapi import Depends, FastAPI, HTTPException
from fastapi.encoders import jsonable_encoder
from fastapi.responses import JSONResponse
from psycopg.rows import dict_row
from pydantic import BaseModel

logging.basicConfig(level=logging.INFO, format="%(asctime)s [booking] %(message)s")
log = logging.getLogger("booking")
logging.getLogger("pika").setLevel(logging.WARNING)  # библиотека брокера слишком многословна

# ---------- настройки из переменных окружения ----------
DB_DSN = (
    f"host={os.environ['DB_HOST']} port=5432 dbname={os.environ['DB_NAME']} "
    f"user={os.environ['DB_USER']} password={os.environ['DB_PASSWORD']} "
    "connect_timeout=3"
)
HOLD_TTL = int(os.environ.get("HOLD_TTL_SECONDS", "600"))  # время жизни брони
SEATS_CACHE_TTL = 30                                       # кэш схемы мест, сек
QUEUE = "booking_events"                                   # quorum-очередь

cache = redis.Redis(
    host=os.environ["REDIS_HOST"],
    password=os.environ["REDIS_PASSWORD"],
    decode_responses=True,
    socket_timeout=2,
    socket_connect_timeout=2,
)

RABBIT_PARAMS = pika.ConnectionParameters(
    host=os.environ["RABBIT_HOST"],
    credentials=pika.PlainCredentials(os.environ["RABBIT_USER"], os.environ["RABBIT_PASSWORD"]),
    socket_timeout=3,
    blocked_connection_timeout=5,
    connection_attempts=1,
)

from telemetry import instrument
app = FastAPI(title="booking")
instrument(app)


# ---------- вспомогательные функции ----------
def db():
    """Новое соединение на каждый запрос (через HAProxy -> текущий master)."""
    return psycopg.connect(DB_DSN, row_factory=dict_row)


def hold_key(session_id, row, seat):
    """Ключ временной брони места в Redis."""
    return f"hold:{session_id}:{row}:{seat}"


def seats_key(session_id):
    """Ключ кэша схемы мест сеанса."""
    return f"booking:seats:{session_id}"


def invalidate_seats(session_id):
    """Инвалидация кэша: после записи в БД старая схема мест неверна."""
    cache.delete(seats_key(session_id))
    log.info("кэш инвалидирован: %s", seats_key(session_id))


def publish_event(event):
    """Публикует событие в quorum-очередь RabbitMQ.

    Соединение идёт через HAProxy. Если узел брокера упал, повторяем
    попытку: HAProxy отправит нас на живой узел. Подтверждение брокера
    (publisher confirm) гарантирует, что сообщение записано на большинстве
    узлов, то есть не потеряется.
    """
    body = json.dumps(event).encode()
    for attempt in range(1, 7):
        try:
            conn = pika.BlockingConnection(RABBIT_PARAMS)
            ch = conn.channel()
            ch.queue_declare(queue=QUEUE, durable=True, arguments={"x-queue-type": "quorum"})
            ch.confirm_delivery()
            ch.basic_publish(
                exchange="",
                routing_key=QUEUE,
                body=body,
                properties=pika.BasicProperties(delivery_mode=2, content_type="application/json"),
                mandatory=True,
            )
            conn.close()
            log.info("событие опубликовано: %s", event)
            return
        except Exception as exc:
            log.warning("брокер недоступен (попытка %d из 6): %r", attempt, exc)
            time.sleep(2)
    log.error("событие НЕ опубликовано: %s", event)
    raise HTTPException(
        503,
        "Изменение сохранено, но брокер сообщений недоступен. "
        "Если билет не появился, нажмите «Запросить билет ещё раз».",
    )


def drop_expired(conn):
    """Удаляет неоплаченные брони, у которых истёк ключ в Redis (прошло 10 минут)."""
    rows = conn.execute("SELECT * FROM bookings WHERE status = 'reserved'").fetchall()
    for b in rows:
        if not cache.exists(hold_key(b["session_id"], b["row_num"], b["seat_num"])):
            conn.execute("DELETE FROM bookings WHERE id = %s AND status = 'reserved'", (b["id"],))
            cache.delete(seats_key(b["session_id"]))
            log.info("бронь %s истекла и удалена", b["id"])


# ---------- обработка ошибок ----------
@app.exception_handler(psycopg.Error)
def db_error(request, exc):
    log.error("ошибка БД: %s", exc)
    return JSONResponse(status_code=503, content={"detail": "booking: база данных недоступна"})


@app.exception_handler(redis.RedisError)
def redis_error(request, exc):
    log.error("ошибка Redis: %s", exc)
    return JSONResponse(status_code=503, content={"detail": "booking: Redis недоступен"})


# ---------- API ----------
from accounts import install
buyer = install(app, db)


class BookingIn(BaseModel):
    session_id: int
    row: int
    seat: int
    customer_name: str


@app.get("/hello")
def hello():
    return {"service": "booking", "message": "Привет от сервиса booking"}


@app.get("/sessions/{session_id}/seats")
def seats(session_id: int):
    """Схема мест сеанса: размеры зала и список занятых мест (через кэш)."""
    key = seats_key(session_id)

    # 1. Сначала кэш
    cached = cache.get(key)
    if cached is not None:
        log.info("cache hit: %s", key)
        return json.loads(cached)

    # 2. Промах: читаем из БД
    log.info("cache miss: %s -> читаем из БД", key)
    with db() as conn:
        drop_expired(conn)
        hall = conn.execute(
            """SELECT h.rows_count, h.seats_per_row
               FROM sessions s JOIN halls h ON h.id = s.hall_id
               WHERE s.id = %s""",
            (session_id,),
        ).fetchone()
        if hall is None:
            raise HTTPException(404, "Сеанс не найден")
        taken = conn.execute(
            """SELECT row_num AS row, seat_num AS seat, status
               FROM bookings WHERE session_id = %s""",
            (session_id,),
        ).fetchall()

    data = {
        "session_id": session_id,
        "rows": hall["rows_count"],
        "seats_per_row": hall["seats_per_row"],
        "taken": taken,
    }
    # 3. Запись в кэш
    cache.set(key, json.dumps(data), ex=SEATS_CACHE_TTL)
    return data


@app.post("/bookings", status_code=201)
def create_booking(data: BookingIn, email: str = Depends(buyer)):
    """Бронь места: INSERT в БД + ключ в Redis с TTL."""
    key = hold_key(data.session_id, data.row, data.seat)

    with db() as conn:
        drop_expired(conn)

        # Проверяем, что сеанс и место существуют
        hall = conn.execute(
            """SELECT h.rows_count, h.seats_per_row
               FROM sessions s JOIN halls h ON h.id = s.hall_id
               WHERE s.id = %s""",
            (data.session_id,),
        ).fetchone()
        if hall is None:
            raise HTTPException(404, "Сеанс не найден")
        if not (1 <= data.row <= hall["rows_count"] and 1 <= data.seat <= hall["seats_per_row"]):
            raise HTTPException(400, "Такого места в зале нет")

        # Временная бронь в Redis: SET NX — только если ключа ещё нет.
        # Ключ сам исчезнет через HOLD_TTL секунд.
        if not cache.set(key, email, nx=True, ex=HOLD_TTL):
            raise HTTPException(409, "Место уже забронировано другим покупателем")

        # 1. Запись в БД (INSERT)
        try:
            booking = conn.execute(
                """INSERT INTO bookings (session_id, row_num, seat_num, customer_name, customer_email)
                   VALUES (%s, %s, %s, %s, %s) RETURNING *""",
                (data.session_id, data.row, data.seat, data.customer_name, email),
            ).fetchone()
            conn.commit()
        except psycopg.errors.UniqueViolation:
            # Место уже куплено (в БД есть оплаченная запись)
            cache.delete(key)
            raise HTTPException(409, "Место уже занято")
        except psycopg.Error:
            # БД недоступна: снимаем временную бронь, чтобы место не "зависло"
            cache.delete(key)
            raise

    log.info("бронь %s создана: сеанс %s, ряд %s, место %s",
             booking["id"], data.session_id, data.row, data.seat)
    # 2. Инвалидация кэша
    invalidate_seats(data.session_id)
    # 3. Событие в брокер
    publish_event({"type": "booking.created", "booking_id": booking["id"],
                   "email": booking["customer_email"]})
    return booking


@app.post("/bookings/{booking_id}/pay")
def pay_booking(booking_id: int, email: str = Depends(buyer)):
    """Оплата брони (заглушка: платёж всегда успешен). UPDATE статуса на paid."""
    with db() as conn:
        booking = conn.execute("SELECT * FROM bookings WHERE id = %s AND customer_email = %s FOR UPDATE", (booking_id, email)).fetchone()
        if booking is None:
            raise HTTPException(404, "Бронь не найдена")

        event = {"type": "booking.paid", "booking_id": booking_id,
                 "email": booking["customer_email"]}

        if booking["status"] == "paid":
            # Повторный вызов: ничего не меняем, только ещё раз отправляем
            # событие (notifier не выдаст второй билет на ту же бронь).
            publish_event(event)
            return booking

        key = hold_key(booking["session_id"], booking["row_num"], booking["seat_num"])
        if not cache.exists(key):
            # 10 минут прошли: бронь больше не действует
            conn.execute("DELETE FROM bookings WHERE id = %s", (booking_id,))
            conn.commit()
            invalidate_seats(booking["session_id"])
            raise HTTPException(410, "Время брони истекло, забронируйте место заново")

        # Здесь был бы вызов платёжной системы. В учебном проекте — заглушка.
        log.info("оплата-заглушка: бронь %s оплачена", booking_id)

        # 1. Запись в БД (UPDATE)
        booking = conn.execute(
            "UPDATE bookings SET status = 'paid', paid_at = now() WHERE id = %s RETURNING *",
            (booking_id,),
        ).fetchone()
        conn.commit()

    # Место теперь занято навсегда, временная бронь больше не нужна
    cache.delete(key)
    # 2. Инвалидация кэша
    invalidate_seats(booking["session_id"])
    # 3. Событие в брокер: notifier выдаст билет
    publish_event(event)
    return booking


@app.delete("/bookings/{booking_id}")
def cancel_booking(booking_id: int, email: str = Depends(buyer)):
    """Отмена неоплаченной брони: DELETE из БД."""
    with db() as conn:
        booking = conn.execute("SELECT * FROM bookings WHERE id = %s AND customer_email = %s FOR UPDATE", (booking_id, email)).fetchone()
        if booking is None:
            raise HTTPException(404, "Бронь не найдена")
        if booking["status"] == "paid":
            raise HTTPException(409, "Оплаченный билет отменить нельзя")

        # 1. Запись в БД (DELETE)
        conn.execute("DELETE FROM bookings WHERE id = %s", (booking_id,))
        conn.commit()

    cache.delete(hold_key(booking["session_id"], booking["row_num"], booking["seat_num"]))
    log.info("бронь %s отменена", booking_id)
    # 2. Инвалидация кэша
    invalidate_seats(booking["session_id"])
    # 3. Событие в брокер
    publish_event({"type": "booking.cancelled", "booking_id": booking_id,
                   "email": booking["customer_email"]})
    return {"cancelled": booking_id}


@app.get("/bookings")
def my_bookings(email: str = Depends(buyer)):
    """Мои брони и билеты (SELECT). Билет появляется после работы notifier."""
    with db() as conn:
        drop_expired(conn)
        rows = conn.execute(
            """SELECT b.id, b.session_id, b.row_num, b.seat_num, b.status,
                      b.created_at, b.paid_at,
                      m.title AS movie, h.name AS hall, s.starts_at, s.price,
                      t.code AS ticket_code, t.issued_at AS ticket_issued_at
               FROM bookings b
               JOIN sessions s ON s.id = b.session_id
               JOIN movies   m ON m.id = s.movie_id
               JOIN halls    h ON h.id = s.hall_id
               LEFT JOIN tickets t ON t.booking_id = b.id
               WHERE b.customer_email = %s
               ORDER BY b.id DESC""",
            (email,),
        ).fetchall()

    result = jsonable_encoder(rows)
    # Для неоплаченной брони показываем, сколько секунд она ещё действует
    for b in result:
        if b["status"] == "reserved":
            b["expires_in"] = max(cache.ttl(hold_key(b["session_id"], b["row_num"], b["seat_num"])), 0)
    return result
