# PostgreSQL 16 + Patroni (управляет репликацией и автоматическим failover)
FROM postgres:16-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3-venv curl \
 && python3 -m venv /opt/patroni \
 && /opt/patroni/bin/pip install --no-cache-dir --retries 10 --timeout 60 "patroni[etcd3]==4.0.*" "psycopg[binary]" \
 && rm -rf /var/lib/apt/lists/*

ENV PATH=/opt/patroni/bin:$PATH \
    PATRONICTL_CONFIG_FILE=/etc/patroni/patroni.yml

COPY patroni.yml /etc/patroni/patroni.yml
COPY post_bootstrap.sh /usr/local/bin/post_bootstrap.sh
RUN chmod +x /usr/local/bin/post_bootstrap.sh

USER postgres
ENTRYPOINT ["patroni", "/etc/patroni/patroni.yml"]
