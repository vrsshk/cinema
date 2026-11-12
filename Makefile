# Онлайн-кинотеатр: команды сборки, запуска и демонстраций.
# Список команд: make help

.PHONY: help env build up down clean logs status hello \
        cache-demo db-show \
        fw-apply fw-show fw-test fw-break fw-restore fw-clear \
        db-status db-failover mq-status mq-failover \
        backup db-wipe restore

help:            ## Показать список команд
	@grep -E '^[a-z-]+:.*##' Makefile | awk -F ':.*## ' '{ printf "  make %-12s %s\n", $$1, $$2 }'

# ---------- сборка и запуск ----------
env:             ## Создать .env со случайными паролями (если его ещё нет)
	@./scripts/make-env.sh

build: env       ## Собрать образы
	docker compose build

up: env          ## Поднять весь стек и дождаться готовности
	docker compose up -d
	@./scripts/wait-ready.sh

down:            ## Остановить стек (данные в томах сохраняются)
	docker compose down

clean:           ## Остановить стек и удалить все данные (тома)
	docker compose down -v

logs:            ## Логи; один сервис: make logs S=booking
	docker compose logs -f --tail=50 $(S)

status:          ## Контейнеры, /hello всех сервисов, память
	@./scripts/status.sh

hello: status    ## То же, что status

# ---------- этап 3: БД, кэш, брокер ----------
cache-demo:      ## Показать cache miss / cache hit и ключи Redis с TTL
	@./scripts/cache-demo.sh

db-show:         ## Показать последние брони и билеты в БД
	@./scripts/db-show.sh

# ---------- этап 4: файрвол (нужен пароль sudo) ----------
fw-apply:        ## Применить правила файрвола (DOCKER-USER)
	@./scripts/fw-apply.sh

fw-show:         ## Показать действующие правила и счётчики
	@./scripts/fw-show.sh

fw-test:         ## Проверить разрешённый и запрещённый трафик из контейнеров
	@./scripts/fw-test.sh

fw-break:        ## Удалить правило booking -> БД (покупка сломается)
	@./scripts/fw-break.sh

fw-restore:      ## Вернуть правило booking -> БД
	@./scripts/fw-restore.sh

fw-clear:        ## Снять все правила проекта (файрвол выключен)
	@./scripts/fw-clear.sh

# ---------- этап 5: надёжность ----------
db-status:       ## Кто master PostgreSQL, состояние кластера
	@./scripts/db-status.sh

db-failover:     ## Убить master PostgreSQL и показать переключение
	@./scripts/db-failover.sh

mq-status:       ## Состояние кластера RabbitMQ и очереди
	@./scripts/mq-status.sh

mq-failover:     ## Убить лидера очереди RabbitMQ и показать переключение
	@./scripts/mq-failover.sh

backup:          ## Сделать резервную копию БД в backups/
	@./scripts/backup.sh

db-wipe:         ## Удалить все данные из БД (для демонстрации восстановления)
	@./scripts/db-wipe.sh

restore:         ## Восстановить БД из последней копии (или FILE=путь)
	@./scripts/restore.sh $(FILE)
