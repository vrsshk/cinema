-- Схема БД онлайн-кинотеатра.
-- Владельцы таблиц по смыслу: catalog — movies, halls, sessions;
-- booking — bookings; notifier — tickets.

CREATE TABLE IF NOT EXISTS cinema_users (
    email TEXT PRIMARY KEY,
    role TEXT NOT NULL CHECK (role IN ('viewer','buyer','admin')),
    salt BYTEA NOT NULL,
    hash BYTEA NOT NULL
);

CREATE TABLE movies (
    id           SERIAL PRIMARY KEY,
    title        TEXT NOT NULL,
    genre        TEXT NOT NULL,
    duration_min INT  NOT NULL
);

CREATE TABLE halls (
    id            SERIAL PRIMARY KEY,
    name          TEXT NOT NULL,
    rows_count    INT  NOT NULL,   -- сколько рядов
    seats_per_row INT  NOT NULL    -- сколько мест в ряду
);

CREATE TABLE sessions (
    id        SERIAL PRIMARY KEY,
    movie_id  INT NOT NULL REFERENCES movies(id),
    hall_id   INT NOT NULL REFERENCES halls(id),
    starts_at TIMESTAMPTZ NOT NULL,
    price     INT NOT NULL            -- цена билета, руб.
);

-- Бронь места. status: reserved (временная бронь) или paid (оплачено).
CREATE TABLE bookings (
    id             SERIAL PRIMARY KEY,
    session_id     INT  NOT NULL REFERENCES sessions(id),
    row_num        INT  NOT NULL,
    seat_num       INT  NOT NULL,
    customer_name  TEXT NOT NULL,
    customer_email TEXT NOT NULL,
    status         TEXT NOT NULL DEFAULT 'reserved'
                   CHECK (status IN ('reserved', 'paid')),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    paid_at        TIMESTAMPTZ,
    -- одно место на сеансе нельзя забронировать дважды
    UNIQUE (session_id, row_num, seat_num)
);

CREATE INDEX bookings_email_idx ON bookings (customer_email);

-- Билет выдаёт notifier после события об оплате.
-- UNIQUE(booking_id): повторная доставка события не создаст второй билет.
CREATE TABLE tickets (
    id         SERIAL PRIMARY KEY,
    booking_id INT  NOT NULL UNIQUE REFERENCES bookings(id) ON DELETE CASCADE,
    code       TEXT NOT NULL UNIQUE,
    issued_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
