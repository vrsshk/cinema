#!/bin/sh
# Выполняется Patroni один раз при создании кластера (на первом master).
# Создаёт пользователя и базу приложения, схему и тестовые данные.
# На standby всё это попадает через репликацию.
set -e

psql -v ON_ERROR_STOP=1 -U postgres -d postgres <<SQL
CREATE USER ${APP_DB_USER} PASSWORD '${APP_DB_PASSWORD}';
CREATE DATABASE ${APP_DB_NAME} OWNER ${APP_DB_USER};
SQL

# Таблицы создаём от имени пользователя приложения, чтобы он был их владельцем
psql -v ON_ERROR_STOP=1 -U postgres -d "${APP_DB_NAME}" \
     -c "SET ROLE ${APP_DB_USER}" \
     -f /db/schema.sql \
     -f /db/seed.sql
