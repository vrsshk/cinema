# Онлайн-кинотеатр

Учебный проект по курсу «Безопасность высоконагруженных систем»:
микросервисное приложение для покупки билетов на киносеансы.
Весь стек запускается на одной машине через `docker compose`.

- Как показать каждый пункт задания: [docs/demo.md](docs/demo.md)
- Показатели надёжности (MTBF, MTTR, SLI, SLO, SLA): [docs/reliability.md](docs/reliability.md)

## 1. Что это за приложение

Покупатель открывает страницу, выбирает сеанс, видит схему зала, бронирует
место, оплачивает бронь и получает билет.

Функции:

| Функция | Что происходит |
|---|---|
| Список сеансов | фильм, зал, время, цена; читается через кэш Redis |
| Схема мест | свободные, забронированные и купленные места сеанса |
| Бронь места | место закрепляется за покупателем на 10 минут |
| Оплата | заглушка: платёж всегда успешен, бронь получает статус «оплачено» |
| Отмена брони | неоплаченная бронь удаляется, место освобождается |
| Мои билеты | список броней и выданных билетов по e-mail покупателя |
| Выдача билета | отдельный сервис получает событие об оплате и создаёт билет |

Авторизации нет: покупатель определяется по e-mail, который он вводит на
странице. Для учебного проекта этого достаточно.

### Почему микросервисы

- **Разная нагрузка.** Афишу и схему зала смотрят намного чаще, чем покупают
  билеты. Сервис чтения (catalog) можно масштабировать отдельно от сервиса
  записи (booking).
- **Изоляция отказов.** Если упал notifier, билеты выдаются с задержкой, но
  бронь и оплата работают: события ждут в очереди. Если упал booking, афиша
  всё равно открывается.
- **Минимальные права.** Каждому сервису разрешён доступ только к тому, что
  ему нужно: catalog не ходит в брокер, notifier не ходит в Redis, front не
  видит сегмент данных вообще. В монолите такое разделение невозможно — у
  одного процесса есть доступ ко всему.
- **Независимые изменения.** Сервис можно пересобрать и перезапустить, не
  останавливая остальные.

Цена такого решения — больше компонентов и сетевых взаимодействий. Для
системы продажи билетов с пиками нагрузки перед премьерами это оправдано.

## 2. Архитектура (C4)

### C1 — контекст

Кто пользуется системой и с чем она связана.

```mermaid
flowchart TB
    customer(["Покупатель<br/>[человек]<br/>выбирает сеанс, бронирует<br/>и оплачивает билет"])
    admin(["Администратор<br/>[человек]<br/>запускает систему, следит<br/>за кластерами, делает бэкапы"])
    cinema["Онлайн-кинотеатр<br/>[система]<br/>продажа билетов на киносеансы"]
    pay["Платёжная система<br/>[внешняя система]<br/>в проекте заменена заглушкой"]

    customer -->|"смотрит сеансы, покупает билеты<br/>(HTTP, браузер)"| cinema
    admin -->|"управляет и наблюдает<br/>(make, docker, служебные страницы)"| cinema
    cinema -->|"проводит оплату"| pay

    classDef person fill:#08427b,stroke:#052e56,color:#ffffff
    classDef system fill:#1168bd,stroke:#0b4884,color:#ffffff
    classDef external fill:#8a8a8a,stroke:#6b6b6b,color:#ffffff
    class customer,admin person
    class cinema system
    class pay external
```

### C2 — контейнеры

Из каких частей состоит система и кто к кому обращается.

```mermaid
flowchart TB
    customer(["Покупатель<br/>[человек]"])

    subgraph cinema ["Онлайн-кинотеатр"]
        gateway["gateway<br/>[nginx]<br/>единственная точка входа"]
        front["front<br/>[nginx, HTML и JS]<br/>страница кинотеатра"]
        catalog["catalog<br/>[Python, FastAPI]<br/>фильмы, залы, сеансы"]
        booking["booking<br/>[Python, FastAPI]<br/>бронь, оплата, отмена"]
        notifier["notifier<br/>[Python, FastAPI]<br/>выдаёт билеты по событиям"]
        haproxy["HAProxy<br/>[haproxy]<br/>вход в сегмент данных"]
        redis[("Redis<br/>кэш и брони с TTL")]
        pg[("PostgreSQL<br/>Patroni: master и standby, etcd<br/>сеансы, брони, билеты")]
        mq[["RabbitMQ<br/>3 узла, quorum-очередь<br/>события о бронях"]]
    end

    customer -->|"HTTP, порт 8080"| gateway
    gateway -->|"страница"| front
    gateway -->|"/api/catalog"| catalog
    gateway -->|"/api/booking"| booking
    gateway -->|"/hello"| notifier

    catalog -->|"кэш сеансов"| redis
    booking -->|"кэш мест, брони"| redis
    catalog -->|"SQL"| haproxy
    booking -->|"SQL, AMQP"| haproxy
    notifier -->|"SQL, AMQP"| haproxy

    haproxy -->|"SQL на master"| pg
    haproxy -->|"AMQP на живой узел"| mq

    classDef person fill:#08427b,stroke:#052e56,color:#ffffff
    classDef container fill:#438dd5,stroke:#2e6295,color:#ffffff
    classDef store fill:#2f6f4f,stroke:#1f4a35,color:#ffffff
    class customer person
    class gateway,front,catalog,booking,notifier,haproxy container
    class redis,pg,mq store
```

## 3. Компоненты

| Контейнер | Образ | Назначение | Лимит памяти |
|---|---|---|---|
| cinema-gateway | nginx | точка входа, порт 8080 на хосте | 32 МБ |
| cinema-front | nginx | статическая страница | 32 МБ |
| cinema-catalog | FastAPI | сеансы (чтение, кэш) | 128 МБ |
| cinema-booking | FastAPI | бронь, оплата, отмена, мои билеты | 128 МБ |
| cinema-notifier | FastAPI | потребитель событий, выдача билетов | 128 МБ |
| cinema-haproxy | haproxy | направляет SQL на master, AMQP на живые узлы | 64 МБ |
| cinema-patroni1, 2 | PostgreSQL 16 + Patroni | master и standby | 2 × 384 МБ |
| cinema-etcd | etcd | хранит, кто сейчас master | 128 МБ |
| cinema-redis | redis | кэш и временные брони | 64 МБ |
| cinema-rabbit1, 2, 3 | RabbitMQ 4 | кластер брокера | 3 × 400 МБ |

Сумма лимитов — около 2,7 ГБ (требование — не больше 3,5 ГБ). Фактически
стек занимает меньше 1 ГБ (`make status`).

### Как проходит покупка билета

1. Страница запрашивает сеансы: `gateway → catalog`. catalog смотрит в Redis
   (`cache hit`), при промахе читает БД и кладёт ответ в кэш на 60 секунд.
2. Схема мест: `gateway → booking`, тоже через кэш (30 секунд).
3. Бронь: booking ставит в Redis ключ `hold:сеанс:ряд:место` с TTL 10 минут
   и делает `INSERT` в таблицу `bookings`. Пока ключ жив, место занято. Если
   бронь не оплатили, ключ исчезает и строка удаляется.
4. Оплата: `UPDATE` статуса на `paid`, затем инвалидация кэша схемы мест,
   затем событие `booking.paid` в очередь RabbitMQ.
5. notifier получает событие, делает `INSERT` в таблицу `tickets` и пишет
   строку в лог. Страница показывает код билета.
6. Отмена: `DELETE` брони, инвалидация кэша, событие `booking.cancelled`.

Порядок записи везде один: **БД → инвалидация кэша → событие в брокер**.

### Отказоустойчивость

- **PostgreSQL.** Patroni на каждом узле следит за своим PostgreSQL и держит
  в etcd ключ лидера. Если master перестал продлевать ключ (20 секунд),
  standby становится master. HAProxy каждые 2 секунды спрашивает у Patroni
  (`GET /primary`), кто master, и отправляет запросы только ему. Репликация
  синхронная, поэтому оплаченные билеты при падении master не теряются.
- **RabbitMQ.** Очередь `booking_events` — quorum queue: у неё есть копия на
  каждом из трёх узлов, запись подтверждается большинством. При падении
  узла-лидера оставшиеся два выбирают нового. Сервисы подключаются через
  HAProxy и при обрыве переподключаются к живому узлу.

## 4. Сети и зоны доверия

Три сети Docker с явными подсетями, у каждого контейнера фиксированный IP.

| Сеть | Подсеть | Зона доверия | Контейнеры |
|---|---|---|---|
| public | 172.28.1.0/24 | недоверенная: сюда приходят запросы снаружи | gateway (.10) |
| internal | 172.28.2.0/24 | приложение: доступ только через gateway | gateway (.10), front (.20), catalog (.21), booking (.22), notifier (.23) |
| data | 172.28.3.0/24 | данные: самая защищённая зона | haproxy (.10), patroni1 (.11), patroni2 (.12), etcd (.13), redis (.14), rabbit1–3 (.31–.33), а также вторые интерфейсы catalog (.21), booking (.22), notifier (.23) |

```mermaid
flowchart LR
    user([Браузер]) -->|8080| gw
    subgraph public [public 172.28.1.0/24]
        gw[gateway]
    end
    subgraph internal [internal 172.28.2.0/24]
        front
        catalog
        booking
        notifier
    end
    subgraph data [data 172.28.3.0/24]
        haproxy --> patroni1 & patroni2
        haproxy --> rabbit1 & rabbit2 & rabbit3
        patroni1 & patroni2 --> etcd
        redis
    end
    gw --> front & catalog & booking & notifier
    catalog --> haproxy & redis
    booking --> haproxy & redis
    notifier --> haproxy
```

Как устроены границы:

- gateway стоит на границе public и internal (два интерфейса). В сегмент
  data у него интерфейса нет.
- front находится только в internal: до данных ему не добраться.
- catalog, booking и notifier имеют по два интерфейса: в internal принимают
  запросы от gateway, через data ходят к данным. Так работает сервер
  приложений с двумя сетевыми картами.
- Из сегмента data наружу опубликованы только две служебные страницы, и
  только на `127.0.0.1` хоста: статистика HAProxy (7000) и RabbitMQ
  management UI (15672).

### Файрвол

Правила лежат в [firewall/rules.v4](firewall/rules.v4) и загружаются в
цепочку `DOCKER-USER` командой `make fw-apply`. Docker пропускает через эту
цепочку весь трафик контейнеров до своих собственных правил.

Политика: **запрещено всё, что не разрешено явно**. Правила фильтруют не
только трафик между сетями, но и трафик внутри одной сети (например,
booking не может обратиться к PostgreSQL в обход HAProxy). Для этого в ядре
должен быть включён `br_netfilter`; `make fw-apply` проверяет это и при
необходимости включает.

Таблица действующих правил (то же показывает `make fw-show`):

| № | Направление | Протокол | Источник | Назначение | Порт | Действие |
|---|---|---|---|---|---|---|
| 1 | любое (ответные пакеты установленных соединений) | любой | любой | любой | — | ACCEPT |
| 2 | снаружи → public | TCP | любой | gateway 172.28.1.10 | 80 | ACCEPT |
| 3 | internal → internal | TCP | gateway 172.28.2.10 | front 172.28.2.20 | 80 | ACCEPT |
| 4 | internal → internal | TCP | gateway 172.28.2.10 | catalog 172.28.2.21 | 8000 | ACCEPT |
| 5 | internal → internal | TCP | gateway 172.28.2.10 | booking 172.28.2.22 | 8000 | ACCEPT |
| 6 | internal → internal | TCP | gateway 172.28.2.10 | notifier 172.28.2.23 | 8000 | ACCEPT |
| 7 | сервис → data | TCP | catalog 172.28.3.21 | haproxy 172.28.3.10 | 5432 | ACCEPT |
| 8 | сервис → data | TCP | catalog 172.28.3.21 | redis 172.28.3.14 | 6379 | ACCEPT |
| 9 | сервис → data | TCP | booking 172.28.3.22 | haproxy 172.28.3.10 | 5432 | ACCEPT |
| 10 | сервис → data | TCP | booking 172.28.3.22 | haproxy 172.28.3.10 | 5672 | ACCEPT |
| 11 | сервис → data | TCP | booking 172.28.3.22 | redis 172.28.3.14 | 6379 | ACCEPT |
| 12 | сервис → data | TCP | notifier 172.28.3.23 | haproxy 172.28.3.10 | 5432 | ACCEPT |
| 13 | сервис → data | TCP | notifier 172.28.3.23 | haproxy 172.28.3.10 | 5672 | ACCEPT |
| 14 | data → data | TCP | haproxy 172.28.3.10 | patroni1 172.28.3.11 | 5432, 8008 | ACCEPT |
| 15 | data → data | TCP | haproxy 172.28.3.10 | patroni2 172.28.3.12 | 5432, 8008 | ACCEPT |
| 16 | data → data | TCP | haproxy 172.28.3.10 | rabbit1 172.28.3.31 | 5672, 15672 | ACCEPT |
| 17 | data → data | TCP | haproxy 172.28.3.10 | rabbit2 172.28.3.32 | 5672, 15672 | ACCEPT |
| 18 | data → data | TCP | haproxy 172.28.3.10 | rabbit3 172.28.3.33 | 5672, 15672 | ACCEPT |
| 19 | data → data | TCP | patroni1 172.28.3.11 | etcd 172.28.3.13 | 2379 | ACCEPT |
| 20 | data → data | TCP | patroni2 172.28.3.12 | etcd 172.28.3.13 | 2379 | ACCEPT |
| 21 | data → data | TCP | patroni1 172.28.3.11 | patroni2 172.28.3.12 | 5432, 8008 | ACCEPT |
| 22 | data → data | TCP | patroni2 172.28.3.12 | patroni1 172.28.3.11 | 5432, 8008 | ACCEPT |
| 23 | data → data | TCP | rabbit1–3 172.28.3.31–33 | rabbit1–3 172.28.3.31–33 | 4369, 25672, 35672–35682 | ACCEPT |
| 24 | любое | любой | 172.28.0.0/16 | любой | любой | DROP |
| 25 | любое | любой | любой | 172.28.0.0/16 | любой | DROP |

Пояснения к портам: 5432 — PostgreSQL, 8008 — REST API Patroni (проверка,
кто master), 2379 — etcd, 6379 — Redis, 5672 — AMQP, 15672 — management UI,
4369 и 25672 — связь узлов RabbitMQ между собой, 35672–35682 — утилиты
командной строки RabbitMQ (`rabbitmqctl`).

Что важно знать:

- Запрещающие правила 24 и 25 ограничены сетями проекта (172.28.0.0/16),
  чтобы не сломать другие контейнеры на этой машине. Контейнерам проекта
  запрещён и выход в интернет.
- `make fw-apply` очищает цепочку `DOCKER-USER` и заполняет её заново. Если
  в ней были чужие правила, они пропадут.
- Правила не переживают перезагрузку WSL. После перезагрузки нужно снова
  выполнить `make fw-apply`.
- Запросы с самого хоста (браузер → `localhost:8080`, служебные страницы)
  через `DOCKER-USER` не проходят: это локальный трафик хоста, а не
  пересылаемый.

Команды файрвола требуют прав root и по умолчанию вызывают `sudo`. Если
`sudo` недоступен, можно добавить `FW_VIA_DOCKER=1` (например,
`make fw-apply FW_VIA_DOCKER=1`): тогда `iptables` запускается в
привилегированном контейнере в сетевом пространстве хоста.

## 5. Сборка и запуск с нуля

Нужны: Docker Engine с плагином compose, `make`, `python3`, `curl`.
Проверено на Ubuntu в WSL2, Docker 29.

```bash
make env        # создать .env со случайными паролями (один раз)
make build      # собрать образы
make up         # поднять стек и дождаться готовности (1–2 минуты)
make fw-apply   # включить файрвол (спросит пароль sudo)
make status     # убедиться, что всё работает
```

После этого:

| Что | Адрес |
|---|---|
| Страница кинотеатра | http://localhost:8080 |
| RabbitMQ management UI | http://localhost:15672 (логин и пароль — `RABBITMQ_USER`, `RABBITMQ_PASSWORD` из `.env`) |
| Статистика HAProxy | http://localhost:7000 |

Остановка: `make down` (данные сохраняются) или `make clean` (данные
удаляются). Полный список команд: `make help`.

Секреты хранятся только в `.env`, который не попадает в git. Образец —
[.env.example](.env.example).

## 6. Структура репозитория

```
docker-compose.yml     весь стек: сети, контейнеры, лимиты памяти
Makefile               команды сборки, запуска и демонстраций
.env.example           образец настроек и паролей
gateway/               конфиг nginx (маршрутизация)
front/                 конфиг nginx и страница (html/index.html, app.js, style.css)
services/catalog/      сервис catalog (main.py)
services/booking/      сервис booking (main.py)
services/notifier/     сервис notifier (main.py)
patroni/               образ PostgreSQL + Patroni, конфиг, скрипт создания БД
haproxy/               конфиг HAProxy
rabbitmq/              конфиг кластера RabbitMQ
db/schema.sql          схема БД
db/seed.sql            тестовые данные
firewall/rules.v4      правила файрвола
scripts/               скрипты демонстраций (их вызывает Makefile)
backups/               резервные копии БД (в git не попадают)
docs/demo.md           как показать каждый пункт задания
docs/reliability.md    MTBF, MTTR, SLI, SLO, SLA
```

## 7. Упрощения учебного проекта

Сделано сознательно, чтобы уложиться в память и не усложнять код:

- **etcd, HAProxy, Redis и gateway работают в одном экземпляре.** Это
  единые точки отказа. В боевой системе etcd — 3 узла, HAProxy — пара с
  общим IP, Redis — с репликой.
- **Одна база данных на все сервисы.** Таблицы разделены по смыслу, но
  booking читает таблицы catalog напрямую, и у сервисов общий пользователь
  БД.
- **Событие в брокер отправляется после записи в БД**, а не в одной
  транзакции с ней. Если брокер недоступен дольше 30 секунд, оплата
  сохранится, а событие — нет. На этот случай повторный запрос оплаты
  отправляет событие ещё раз (кнопка «Запросить билет ещё раз»).
- **Нет авторизации и HTTPS.**
- **Весь стек на одной машине.** Отказ машины останавливает всё.
