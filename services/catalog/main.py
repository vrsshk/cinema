"""Сервис catalog: фильмы, залы и сеансы (только чтение).

Список сеансов читается через кэш Redis:
сначала Redis, при промахе — БД и запись результата в кэш.
"""
import json
import logging
import os

import psycopg
import redis
from fastapi import FastAPI, HTTPException
from fastapi.encoders import jsonable_encoder
from fastapi.responses import JSONResponse
from psycopg.rows import dict_row

logging.basicConfig(level=logging.INFO, format="%(asctime)s [catalog] %(message)s")
log = logging.getLogger("catalog")

# Настройки приходят из переменных окружения (см. docker-compose.yml)
DB_DSN = (
    f"host={os.environ['DB_HOST']} port=5432 dbname={os.environ['DB_NAME']} "
    f"user={os.environ['DB_USER']} password={os.environ['DB_PASSWORD']} "
    "connect_timeout=3"
)
SESSIONS_CACHE_KEY = "catalog:sessions"
SESSIONS_CACHE_TTL = 60  # секунд

cache = redis.Redis(
    host=os.environ["REDIS_HOST"],
    password=os.environ["REDIS_PASSWORD"],
    decode_responses=True,
    socket_timeout=2,
    socket_connect_timeout=2,
)

from telemetry import instrument
app = FastAPI(title="catalog")
instrument(app)


def db():
    """Новое соединение на каждый запрос.

    Адрес БД — HAProxy, он направляет на текущий master. После failover
    следующий запрос просто попадёт на новый master.
    """
    return psycopg.connect(DB_DSN, row_factory=dict_row)


@app.exception_handler(psycopg.Error)
def db_error(request, exc):
    """Любая ошибка БД -> понятный ответ 503 и строка в логе."""
    log.error("ошибка БД: %s", exc)
    return JSONResponse(status_code=503, content={"detail": "catalog: база данных недоступна"})


# Запрос списка сеансов вместе с фильмом и залом
SESSIONS_SQL = """
    SELECT s.id, s.starts_at, s.price,
           m.title AS movie, m.genre, m.duration_min,
           h.name AS hall, h.rows_count, h.seats_per_row
    FROM sessions s
    JOIN movies m ON m.id = s.movie_id
    JOIN halls  h ON h.id = s.hall_id
"""


@app.get("/hello")
def hello():
    return {"service": "catalog", "message": "Привет от сервиса catalog"}


@app.get("/movies")
def movies():
    with db() as conn:
        return conn.execute("SELECT * FROM movies ORDER BY id").fetchall()


@app.get("/sessions")
def sessions():
    # 1. Сначала смотрим в кэш
    try:
        cached = cache.get(SESSIONS_CACHE_KEY)
    except redis.RedisError as exc:
        # Кэш — не обязательная часть: без Redis просто идём в БД
        log.warning("Redis недоступен: %s", exc)
        cached = None

    if cached is not None:
        log.info("cache hit: %s", SESSIONS_CACHE_KEY)
        return json.loads(cached)

    # 2. Промах: читаем из БД
    log.info("cache miss: %s -> читаем из БД", SESSIONS_CACHE_KEY)
    with db() as conn:
        rows = conn.execute(SESSIONS_SQL + " ORDER BY s.starts_at").fetchall()
    data = jsonable_encoder(rows)

    # 3. Кладём результат в кэш с ограниченным временем жизни
    try:
        cache.set(SESSIONS_CACHE_KEY, json.dumps(data), ex=SESSIONS_CACHE_TTL)
    except redis.RedisError as exc:
        log.warning("не удалось записать в кэш: %s", exc)
    return data


@app.get("/sessions/{session_id}")
def session(session_id: int):
    with db() as conn:
        row = conn.execute(SESSIONS_SQL + " WHERE s.id = %s", (session_id,)).fetchone()
    if row is None:
        raise HTTPException(404, "Сеанс не найден")
    return row
