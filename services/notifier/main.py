"""Сервис notifier: выполняет отдельное действие — выдаёт билеты.

Слушает очередь booking_events в RabbitMQ. На событие booking.paid
создаёт запись в таблице tickets и пишет строку в лог.
Остальные события просто записывает в лог как «уведомления».
"""
import json
import logging
import os
import threading
import time
import uuid

import pika
import psycopg
from fastapi import FastAPI

logging.basicConfig(level=logging.INFO, format="%(asctime)s [notifier] %(message)s")
log = logging.getLogger("notifier")
logging.getLogger("pika").setLevel(logging.WARNING)  # библиотека брокера слишком многословна

DB_DSN = (
    f"host={os.environ['DB_HOST']} port=5432 dbname={os.environ['DB_NAME']} "
    f"user={os.environ['DB_USER']} password={os.environ['DB_PASSWORD']} "
    "connect_timeout=3"
)
QUEUE = "booking_events"

RABBIT_PARAMS = pika.ConnectionParameters(
    host=os.environ["RABBIT_HOST"],
    credentials=pika.PlainCredentials(os.environ["RABBIT_USER"], os.environ["RABBIT_PASSWORD"]),
    heartbeat=30,
    socket_timeout=3,
    connection_attempts=1,
)

from telemetry import instrument
app = FastAPI(title="notifier")
instrument(app)


def issue_ticket(booking_id):
    """Выдаёт билет: INSERT в таблицу tickets.

    ON CONFLICT DO NOTHING: если событие пришло повторно (брокер
    гарантирует доставку «хотя бы один раз»), второй билет не создаётся.
    """
    code = "T-" + uuid.uuid4().hex[:10].upper()
    with psycopg.connect(DB_DSN) as conn:
        row = conn.execute(
            """INSERT INTO tickets (booking_id, code)
               SELECT id, %s FROM bookings WHERE id = %s AND status = 'paid'
               ON CONFLICT (booking_id) DO NOTHING
               RETURNING code""",
            (code, booking_id),
        ).fetchone()
    if row:
        log.info("БИЛЕТ ВЫДАН: бронь %s, код билета %s", booking_id, row[0])
    else:
        log.info("билет для брони %s уже выдан (или бронь не оплачена) — пропускаем", booking_id)


def on_message(channel, method, properties, body):
    """Обработка одного события из очереди."""
    event = json.loads(body)
    log.info("получено событие: %s", event)

    if event.get("type") == "booking.paid":
        # Если БД сейчас недоступна (например, идёт failover), ждём и
        # повторяем. Сообщение не подтверждено, поэтому не потеряется.
        while True:
            try:
                issue_ticket(event["booking_id"])
                break
            except psycopg.Error as exc:
                log.warning("БД недоступна, повтор через 3 с: %s", exc)
                channel.connection.sleep(3)
    else:
        log.info("уведомление %s", event.get("type"))

    # Подтверждаем только после успешной обработки
    channel.basic_ack(delivery_tag=method.delivery_tag)


def consume_forever():
    """Бесконечный цикл потребителя с переподключением при сбое брокера."""
    while True:
        try:
            conn = pika.BlockingConnection(RABBIT_PARAMS)
            ch = conn.channel()
            ch.queue_declare(queue=QUEUE, durable=True, arguments={"x-queue-type": "quorum"})
            ch.basic_qos(prefetch_count=10)
            ch.basic_consume(queue=QUEUE, on_message_callback=on_message)
            log.info("подключён к брокеру, жду события из очереди %s", QUEUE)
            ch.start_consuming()
        except Exception as exc:
            log.warning("нет связи с брокером (%r), переподключение через 2 с", exc)
            time.sleep(2)


@app.on_event("startup")
def start_consumer():
    # Потребитель работает в фоновом потоке рядом с HTTP-сервером
    threading.Thread(target=consume_forever, daemon=True).start()


@app.get("/hello")
def hello():
    return {"service": "notifier", "message": "Привет от сервиса notifier"}
