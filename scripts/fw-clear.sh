#!/bin/bash
# Снимает все правила проекта (цепочка DOCKER-USER становится пустой).
source "$(dirname "$0")/lib.sh"
ipt -F DOCKER-USER
echo "Цепочка DOCKER-USER очищена: файрвол проекта выключен"
