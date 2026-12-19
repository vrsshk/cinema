#!/bin/bash
# Применяет правила файрвола из firewall/rules.v4 к цепочке DOCKER-USER.
source "$(dirname "$0")/lib.sh"

# Без br_netfilter трафик между контейнерами одной сети идёт через мост
# мимо iptables, и правила на него не действуют. Включаем.
if [ "$(cat /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null)" != "1" ]; then
  echo "Включаю br_netfilter"
  root_run modprobe br_netfilter
  root_run sysctl -w net.bridge.bridge-nf-call-iptables=1
fi

# --noflush: остальные цепочки (их ведёт сам Docker) не трогаем.
# Перезаполняем только свою цепочку CINEMA.
root_run iptables-restore --noflush < firewall/rules.v4
ipt -C DOCKER-USER -j CINEMA 2>/dev/null || ipt -I DOCKER-USER 1 -j CINEMA
echo "Правила применены. Посмотреть: make fw-show"
