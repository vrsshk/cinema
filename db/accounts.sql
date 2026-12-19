CREATE TABLE IF NOT EXISTS cinema_users (
    email TEXT PRIMARY KEY,
    role TEXT NOT NULL CHECK (role IN ('viewer','buyer','admin')),
    salt BYTEA NOT NULL,
    hash BYTEA NOT NULL
);
