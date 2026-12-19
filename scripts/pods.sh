#!/bin/bash
# Два настоящих Linux-пода для отдельного показа этапа 6. Порты хоста не публикуются.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} == down ]]; then
  podman rm -f --ignore cinema-lab-lb
  podman pod rm -f --ignore cinema-lab-a cinema-lab-b
  if podman network exists cinema-lab; then podman network rm cinema-lab; fi
  exit
fi
for img in nginx:1.27-alpine haproxy:3.0-alpine; do
  podman image exists "docker.io/library/$img" || docker save "$img" | podman load
done
podman network create --disable-dns --subnet 10.77.18.0/24 cinema-lab
for item in a:11 b:12; do
  name=cinema-lab-${item%:*}
  podman pod create --name "$name" --network cinema-lab --ip "10.77.18.${item#*:}"
  podman run -d --pod "$name" --name "$name-front" \
    -v "$PWD/front/nginx.conf:/etc/nginx/conf.d/default.conf:ro" \
    -v "$PWD/front/html:/usr/share/nginx/html:ro" docker.io/library/nginx:1.27-alpine
done
podman run -d --name cinema-lab-lb --network cinema-lab --ip 10.77.18.5 \
  -v "$PWD/haproxy/pods.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" docker.io/library/haproxy:3.0-alpine
podman pod ps
sleep 5
python3 scripts/load.py --pods
