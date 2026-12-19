#!/bin/bash
source "$(dirname "$0")/lib.sh"
if ipt -C DOCKER-USER -j CINEMA 2>/dev/null; then
  ipt -D DOCKER-USER -j CINEMA
  ipt -F CINEMA
  ipt -X CINEMA
fi
