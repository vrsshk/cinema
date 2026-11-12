#!/bin/bash
# Показывает действующие правила файрвола со счётчиками пакетов.
source "$(dirname "$0")/lib.sh"

title "br_netfilter (1 = мостовой трафик проходит через iptables)"
cat /proc/sys/net/bridge/bridge-nf-call-iptables

title "Цепочка DOCKER-USER"
ipt -L DOCKER-USER -n -v --line-numbers
