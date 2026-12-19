#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source .env
umask 077
mkdir -p tls
if [[ ! -s tls/server.key || ! -s tls/server.crt || ${1:-} == rotate ]]; then
  openssl req -x509 -newkey rsa:3072 -nodes -days 90 -subj '/CN=localhost' \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1${TLS_SAN:+,$TLS_SAN}" \
    -addext 'basicConstraints=critical,CA:FALSE' -addext 'extendedKeyUsage=serverAuth' \
    -keyout tls/new.key -out tls/new.crt
  mv tls/new.key tls/server.key
  mv tls/new.crt tls/server.crt
  chmod 644 tls/server.crt
fi
if [[ ! -s monitor/auth ]]; then
  printf 'admin:%s\n' "$(printf '%s\n' "$ADMIN_PASSWORD" | openssl passwd -apr1 -stdin)" > monitor/auth
  chmod 644 monitor/auth
fi
openssl x509 -in tls/server.crt -noout -dates -fingerprint -sha256
