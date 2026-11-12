#!/bin/bash
# Создаёт .env из .env.example и подставляет случайные пароли вместо change_me.
set -e
cd "$(dirname "$0")/.."

if [ -f .env ]; then
  echo ".env уже существует, не трогаю"
  exit 0
fi

cp .env.example .env
# Каждое вхождение change_me заменяем на свою случайную строку
while grep -q change_me .env; do
  secret=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  sed -i "0,/change_me/s//$secret/" .env
done
chmod 600 .env
echo "Создан .env со случайными паролями"
