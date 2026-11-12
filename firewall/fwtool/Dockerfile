# Маленький образ с iptables: нужен только для режима FW_VIA_DOCKER=1
# (управление файрволом хоста без sudo, см. scripts/lib.sh)
FROM alpine:3.20
RUN apk add --no-cache iptables kmod
