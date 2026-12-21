# Онлайн-кинотеатр

Учебный проект по курсу «Безопасность высоконагруженных систем»:
микросервисное приложение для покупки билетов на киносеансы.
Основной стек запускается на одной машине через Docker Compose. Для отдельного показа этапа 6 используются два пода Podman.

## Быстрый запуск из GitHub

```bash
git clone --branch dev --single-branch https://github.com/vrsshk/cinema.git
cd cinema
```

- **Windows 11** — запустите `windows\Cinema.cmd` двойным щелчком. Понадобится WSL2 с Ubuntu 24.04. При первом запуске подтвердите установку Ubuntu, создайте пользователя Linux и повторите запуск. [Подробная инструкция и диагностика](docs/windows.md).
- **Debian 12 или Ubuntu 22.04/24.04** — выполните `bash start.sh` из каталога проекта в Linux. Потребуются права sudo. Скрипт ставит зависимости через apt, при отсутствии Docker подключает его репозиторий, собирает образы, ждёт готовности сервисов и применяет правила файрвола. Только установка — `bash start.sh install`.
- **Остановка с сохранением данных** — `windows\Stop.cmd` или `bash start.sh stop`. Для повторного запуска используйте ту же команду, что в первый раз.

VirtualBox, SSH-ключи и файлы автора не нужны. Для полного стенда из 29 контейнеров ориентируйтесь на x86-64, 8–10 ГБ памяти для Linux и 25 ГБ свободного диска. Нужны интернет и доступ к реестрам образов. Выберите отдельную Linux-среду без другого стека cinema. Проверьте доступность портов из [раздела 5](#5-сборка-и-запуск-с-нуля) и подсетей 172.28.1.0/24–172.28.4.0/24. При прерывании скачивания запустите скрипт повторно. Секреты, ключ TLS и тома создаются локально. Сохраняйте `.env` вместе с томами и не публикуйте его.

Откройте [кинотеатр](https://localhost:8443). У локального сертификата сравните SHA-256 с выводом запуска. Нажмите **Регистрация**, введите e-mail и пароль из 12–128 печатных ASCII-символов без пробелов, затем **Создать аккаунт**. Роль покупателя и вход предоставляются сразу. Имя нужно при бронировании. Подтверждение почты и восстановление пароля по почте в учебном проекте не предусмотрены. Для управления ролями используйте `admin@cinema.local` и `ADMIN_PASSWORD` из `.env`. После 10 запросов за 60 секунд с одного IP дождитесь освобождения лимита WAF.

[Проверка всех пунктов ДЗ](docs/checklist.md) · [Защита, нагрузка и мониторинг](docs/final.md)

- Как показать каждый пункт задания: [docs/demo.md](docs/demo.md)
- Показатели надёжности (MTBF, MTTR, SLI, SLO, SLA): [docs/reliability.md](docs/reliability.md)

## 1. Что это за приложение

Покупатель открывает страницу, выбирает сеанс, видит схему зала, бронирует
место, оплачивает бронь и получает билет.

Функции:

| Функция | Что происходит |
|---|---|
| Регистрация | создание buyer по e-mail и паролю, вход и выход |
| Список сеансов | фильм, зал, время, цена; читается через кэш Redis |
| Схема мест | свободные, забронированные и купленные места сеанса |
| Бронь места | место закрепляется за покупателем на 10 минут |
| Оплата | заглушка: платёж всегда успешен, бронь получает статус «оплачено» |
| Отмена брони | неоплаченная бронь удаляется, место освобождается |
| Мои билеты | список броней и билетов вошедшего покупателя |
| Выдача билета | отдельный сервис получает событие об оплате и создаёт билет |

Афиша и схема зала доступны всем. Роль viewer разрешает просмотр, buyer — покупку и управление своими бронями.
Администратор дополнительно создаёт учётные записи и назначает роли. booking проверяет владельца при чтении, оплате и отмене.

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

    customer -->|"смотрит сеансы, покупает билеты<br/>(HTTPS, браузер)"| cinema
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
        edge["edge<br/>IP ACL и WAF"]
        balance["HAProxy<br/>roundrobin"]
        front["front<br/>[nginx, HTML и JS]<br/>страница кинотеатра"]
        catalog["catalog и catalog2<br/>[Python, FastAPI]<br/>фильмы, залы, сеансы"]
        booking["booking<br/>[Python, FastAPI]<br/>бронь, оплата, отмена"]
        notifier["notifier<br/>[Python, FastAPI]<br/>выдаёт билеты по событиям"]
        haproxy["HAProxy<br/>[haproxy]<br/>вход в сегмент данных"]
        redis[("Redis<br/>кэш и брони с TTL")]
        pg[("PostgreSQL<br/>Patroni: master и standby, etcd<br/>сеансы, брони, билеты")]
        mq[["RabbitMQ<br/>3 узла, quorum-очередь<br/>события о бронях"]]
    end

    subgraph observability ["Мониторинг и журналы"]
        exporters["Экспортёры Linux, PostgreSQL, Redis, nginx"]
        prom[Prometheus] --> exporters
        Grafana --> prom
        prom --> Alertmanager --> Logstash
        Docker -->|GELF| Logstash --> Elasticsearch
        Kibana --> Elasticsearch
        console --> Grafana & Kibana & prom & Alertmanager
    end
    prom -.->|"метрики сервисов"| edge & catalog & booking & notifier
    customer -->|"HTTPS, порт 8443"| gateway
    gateway --> edge
    edge -->|"страница"| front
    edge -->|"/api/catalog"| balance
    balance --> catalog
    edge -->|"/api/booking"| booking
    edge -->|"/hello"| notifier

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
    class gateway,edge,balance,front,catalog,booking,notifier,haproxy container
    class redis,pg,mq store
```

## 3. Компоненты

| Контейнер | Образ | Назначение | Лимит памяти |
|---|---|---|---|
| cinema-gateway | nginx | точка входа, порт 8443 на хосте | 32 МБ |
| cinema-front | nginx | статическая страница | 32 МБ |
| cinema-catalog, cinema-catalog2 | FastAPI | сеансы (чтение, кэш) | 2 × 128 МБ |
| cinema-booking | FastAPI | бронь, оплата, отмена, мои билеты | 128 МБ |
| cinema-notifier | FastAPI | потребитель событий, выдача билетов | 128 МБ |
| cinema-haproxy | haproxy | направляет SQL на master, AMQP на живые узлы | 64 МБ |
| cinema-patroni1, 2 | PostgreSQL 16 + Patroni | master и standby | 2 × 384 МБ |
| cinema-etcd | etcd | хранит, кто сейчас master | 128 МБ |
| cinema-redis | redis | кэш и временные брони | 64 МБ |
| cinema-rabbit1, 2, 3 | RabbitMQ 4 | кластер брокера | 3 × 400 МБ |
| cinema-edge | FastAPI | проверка IP, URI, методов, типа тела и частоты | — |
| cinema-balance | HAProxy | балансировка между репликами каталога | — |
| cinema-prometheus, grafana, alertmanager | мониторинг | метрики, графики и оповещения | — |
| node, pg1, pg2, redis-metrics, front-metrics, gateway-metrics | экспортёры | системные метрики | — |
| elasticsearch, logstash, kibana, console | журналы и доступ | ELK и локальный HTTPS | — |

На предзащите сумма лимитов составляла около 2,7 ГБ при бюджете 3,5 ГБ. Этот расчёт относился к исходным 13 контейнерам.
Полный стенд содержит 29 контейнеров. Для демонстрации выделено 9 ГБ ОЗУ. Прочерк означает отсутствие отдельного лимита. Фактическое потребление показывает `make status`.

### Как проходит покупка билета

1. Страница запрашивает сеансы: `gateway → edge → balance → catalog`. catalog смотрит в Redis
   (`cache hit`), при промахе читает БД и кладёт ответ в кэш на 60 секунд.
2. Схема мест: `gateway → edge → booking`, тоже через кэш (30 секунд).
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

Четыре сети Docker с явными подсетями, у каждого контейнера фиксированный IP.

| Сеть | Подсеть | Зона доверия | Контейнеры |
|---|---|---|---|
| public | 172.28.1.0/24 | недоверенная: сюда приходят запросы снаружи | gateway (.10) |
| internal | 172.28.2.0/24 | приложение: доступ только через gateway | gateway (.10), front (.20), catalog (.21), booking (.22), notifier (.23), catalog2 (.24), balance (.25), edge (.26), Prometheus (.50), экспортёры (.51–52) |
| data | 172.28.3.0/24 | данные: самая защищённая зона | haproxy (.10), patroni1 (.11), patroni2 (.12), etcd (.13), redis (.14), rabbit1–3 (.31–.33), а также вторые интерфейсы catalog (.21), booking (.22), notifier (.23), catalog2 (.24), Prometheus (.50), экспортёры (.51–53), console (.54) |
| monitor | 172.28.4.0/24 | наблюдение и администрирование | Prometheus (.10), Grafana (.11), node (.12), ELK (.20–22), Alertmanager (.23), console (.24) |

```mermaid
flowchart LR
    user([Браузер]) -->|8080| gw
    subgraph public [public 172.28.1.0/24]
        gw[gateway]
    end
    subgraph internal [internal 172.28.2.0/24]
        edge --> front & booking & notifier
        edge --> balance --> catalog & catalog2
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
    gw --> edge
    catalog2 --> haproxy & redis
    subgraph monitor [monitor 172.28.4.0/24]
        grafana --> prometheus
        prometheus --> alertmanager --> logstash --> elasticsearch
        kibana --> elasticsearch
        console --> grafana & kibana & prometheus & alertmanager
    end
    console -->|7000 и 15672| haproxy
    catalog --> haproxy & redis
    booking --> haproxy & redis
    notifier --> haproxy
```

Как устроены границы:

- gateway стоит на границе public и internal (два интерфейса). В сегмент
  data у него интерфейса нет.
- front находится только в internal: до данных ему не добраться.
- catalog, booking и notifier имеют по два интерфейса: в internal принимают
  запросы через edge или balance, через data ходят к данным. Так работает сервер
  приложений с двумя сетевыми картами.
- Административные страницы открываются через console по HTTPS. Доступ к ним ограничен
  только на `127.0.0.1` хоста: статистика HAProxy (7000) и RabbitMQ
  management UI (15672).

### Файрвол

Правила лежат в [firewall/rules.v4](firewall/rules.v4) и загружаются в
цепочку `CINEMA` из `DOCKER-USER` командой `make fw-apply`. Docker пропускает через эту
цепочку весь трафик контейнеров до своих собственных правил.

Политика: **запрещено всё, что не разрешено явно**. Правила фильтруют не
только трафик между сетями, но и трафик внутри одной сети (например,
booking не может обратиться к PostgreSQL в обход HAProxy). Для этого в ядре
должен быть включён `br_netfilter`; `make fw-apply` проверяет это и при
необходимости включает.

Таблица действующих правил (то же показывает `make fw-show`):

| № | Направление | Протокол | Источник | Назначение | Порт | Действие |
|---|---|---|---|---|---|---|
| 1 | любое (ответные пакеты установленных соединений) | любой | любой | любой | — | RETURN |
| 2 | снаружи → public | TCP | любой | gateway 172.28.1.10 | 443 | ACCEPT |
| 3 | internal → internal | TCP | edge 172.28.2.26 | front 172.28.2.20 | 80 | ACCEPT |
| 4 | internal → internal | TCP | edge 172.28.2.26 | balance 172.28.2.25 | 8080 | ACCEPT |
| 5 | internal → internal | TCP | edge 172.28.2.26 | booking 172.28.2.22 | 8000 | ACCEPT |
| 6 | internal → internal | TCP | edge 172.28.2.26 | notifier 172.28.2.23 | 8000 | ACCEPT |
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
| 24 | internal → internal | TCP | gateway 172.28.2.10 | edge 172.28.2.26 | 8000 | ACCEPT |
| 25 | internal → internal | TCP | balance 172.28.2.25 | catalog 172.28.2.21 | 8000 | ACCEPT |
| 26 | internal → internal | TCP | balance 172.28.2.25 | catalog2 172.28.2.24 | 8000 | ACCEPT |
| 27 | data → data | TCP | catalog2 172.28.3.24 | haproxy 172.28.3.10 | 5432 | ACCEPT |
| 28 | data → data | TCP | catalog2 172.28.3.24 | redis 172.28.3.14 | 6379 | ACCEPT |
| 29 | data → data | TCP | pg1 172.28.3.51 | patroni1 172.28.3.11 | 5432 | ACCEPT |
| 30 | data → data | TCP | pg2 172.28.3.52 | patroni2 172.28.3.12 | 5432 | ACCEPT |
| 31 | data → data | TCP | redis-metrics 172.28.3.53 | redis 172.28.3.14 | 6379 | ACCEPT |
| 32 | internal → internal | TCP | front-metrics 172.28.2.51 | front 172.28.2.20 | 80 | ACCEPT |
| 33 | internal → internal | TCP | gateway-metrics 172.28.2.52 | gateway 172.28.2.10 | 8088 | ACCEPT |
| 34 | monitor → monitor | TCP | prometheus 172.28.4.10 | node 172.28.4.12 | 9100 | ACCEPT |
| 35 | data → data | TCP | prometheus 172.28.3.50 | pg1 172.28.3.51 | 9187 | ACCEPT |
| 36 | data → data | TCP | prometheus 172.28.3.50 | pg2 172.28.3.52 | 9187 | ACCEPT |
| 37 | data → data | TCP | prometheus 172.28.3.50 | redis-metrics 172.28.3.53 | 9121 | ACCEPT |
| 38 | internal → internal | TCP | prometheus 172.28.2.50 | gateway-metrics 172.28.2.52 | 9113 | ACCEPT |
| 39 | internal → internal | TCP | prometheus 172.28.2.50 | front-metrics 172.28.2.51 | 9113 | ACCEPT |
| 40 | internal → internal | TCP | prometheus 172.28.2.50 | balance 172.28.2.25 | 8404 | ACCEPT |
| 41 | data → data | TCP | prometheus 172.28.3.50 | haproxy 172.28.3.10 | 8404 | ACCEPT |
| 42 | data → data | TCP | prometheus 172.28.3.50 | rabbit1 172.28.3.31 | 15692 | ACCEPT |
| 43 | data → data | TCP | prometheus 172.28.3.50 | rabbit2 172.28.3.32 | 15692 | ACCEPT |
| 44 | data → data | TCP | prometheus 172.28.3.50 | rabbit3 172.28.3.33 | 15692 | ACCEPT |
| 45 | data → data | TCP | prometheus 172.28.3.50 | patroni1 172.28.3.11 | 8008 | ACCEPT |
| 46 | data → data | TCP | prometheus 172.28.3.50 | patroni2 172.28.3.12 | 8008 | ACCEPT |
| 47 | data → data | TCP | prometheus 172.28.3.50 | etcd 172.28.3.13 | 2379 | ACCEPT |
| 48 | monitor → monitor | TCP | prometheus 172.28.4.10 | grafana 172.28.4.11 | 3000 | ACCEPT |
| 49 | monitor → monitor | TCP | prometheus 172.28.4.10 | alertmanager 172.28.4.23 | 9093 | ACCEPT |
| 50 | data → data | TCP | prometheus 172.28.3.50 | catalog 172.28.3.21 | 8000 | ACCEPT |
| 51 | data → data | TCP | prometheus 172.28.3.50 | catalog2 172.28.3.24 | 8000 | ACCEPT |
| 52 | internal → internal | TCP | prometheus 172.28.2.50 | edge 172.28.2.26 | 8000 | ACCEPT |
| 53 | data → data | TCP | prometheus 172.28.3.50 | notifier 172.28.3.23 | 8000 | ACCEPT |
| 54 | data → data | TCP | prometheus 172.28.3.50 | booking 172.28.3.22 | 8000 | ACCEPT |
| 55 | monitor → monitor | TCP | grafana 172.28.4.11 | prometheus 172.28.4.10 | 9090 | ACCEPT |
| 56 | monitor → monitor | TCP | logstash 172.28.4.21 | elasticsearch 172.28.4.20 | 9200 | ACCEPT |
| 57 | monitor → monitor | TCP | kibana 172.28.4.22 | elasticsearch 172.28.4.20 | 9200 | ACCEPT |
| 58 | monitor → monitor | TCP | alertmanager 172.28.4.23 | logstash 172.28.4.21 | 8080 | ACCEPT |
| 59 | monitor → monitor | TCP | console 172.28.4.24 | prometheus 172.28.4.10 | 9090 | ACCEPT |
| 60 | monitor → monitor | TCP | console 172.28.4.24 | grafana 172.28.4.11 | 3000 | ACCEPT |
| 61 | monitor → monitor | TCP | console 172.28.4.24 | kibana 172.28.4.22 | 5601 | ACCEPT |
| 62 | monitor → monitor | TCP | console 172.28.4.24 | alertmanager 172.28.4.23 | 9093 | ACCEPT |
| 63 | data → data | TCP | console 172.28.3.54 | haproxy 172.28.3.10 | 7000 | ACCEPT |
| 64 | data → data | TCP | console 172.28.3.54 | haproxy 172.28.3.10 | 15672 | ACCEPT |
| 65 | любое | любой | 172.28.0.0/16 | любой | любой | DROP |
| 66 | любое | любой | любой | 172.28.0.0/16 | любой | DROP |

Пояснения к портам: 5432 — PostgreSQL, 8008 — REST API Patroni (проверка,
кто master), 2379 — etcd, 6379 — Redis, 5672 — AMQP, 15672 — management UI,
4369 и 25672 — связь узлов RabbitMQ между собой, 35672–35682 — утилиты
командной строки RabbitMQ (`rabbitmqctl`).

Что важно знать:

- Запрещающие правила 65 и 66 ограничены сетями проекта (172.28.0.0/16),
  чтобы не сломать другие контейнеры на этой машине. Контейнерам проекта
  запрещён и выход в интернет.
- `make fw-apply` обновляет только CINEMA. Существующие правила DOCKER-USER сохраняются.
- Правила не переживают перезагрузку WSL. После перезагрузки нужно снова
  выполнить `make fw-apply`.
- Запросы с самого хоста (браузер → `localhost:8443`, служебные страницы)
  через `DOCKER-USER` не проходят: это локальный трафик хоста, а не
  пересылаемый.

Команды файрвола требуют прав root и по умолчанию вызывают `sudo`. Если
`sudo` недоступен, можно добавить `FW_VIA_DOCKER=1` (например,
`make fw-apply FW_VIA_DOCKER=1`): тогда `iptables` запускается в
привилегированном контейнере в сетевом пространстве хоста.

## 5. Сборка и запуск с нуля

Для автоматической установки используйте `bash start.sh`. Ниже приведены ручные шаги для демонстрации сборки. Если нет доступа к Docker, добавляйте `sudo` перед командами make после `make env`.

Нужны Docker Engine, Compose ≥ 2.33.1, Buildx, make, bash, curl, python3, openssl, iptables и sudo.
Предзащита проходила на Ubuntu в WSL2. Полный состав проверен на Debian 12 с Docker 29. [Установка на Windows](docs/windows.md).

```bash
make env        # создать .env со случайными паролями (один раз)
make build      # собрать образы
make up         # сначала ELK, затем приложение и проверки готовности
make fw-apply   # включить файрвол (спросит пароль sudo)
make status     # убедиться, что всё работает
```

После этого:

| Что | Адрес |
|---|---|
| Страница кинотеатра | https://localhost:8443 |
| RabbitMQ management UI | https://localhost:15672 (логин и пароль — `RABBITMQ_USER`, `RABBITMQ_PASSWORD` из `.env`) |
| Статистика HAProxy | https://localhost:7000 |
| Grafana | https://localhost:3000 |
| Prometheus | https://localhost:9090 |
| Alertmanager | https://localhost:9093 |
| Kibana | https://localhost:5601 |

Для всех консолей, кроме RabbitMQ, используйте admin и ADMIN_PASSWORD. Для локального сертификата сравните SHA-256 с выводом `make env`. Как выпустить новый сертификат и отозвать доверие к старому, описано в [инструкции](docs/final.md). Повторный запуск без загрузки образов — `make start`, затем `make fw-apply`.

Остановка: `make down` (данные сохраняются) или `make clean` (данные
удаляются). Полный список команд: `make help`.

Пароли хранятся в .env, сертификат и ключ в tls/, хеш доступа к консолям в monitor/auth. Эти файлы исключены из Git.
[.env.example](.env.example).

## 6. Структура репозитория

```
docker-compose.yml     весь стек: сети, контейнеры, лимиты памяти
Makefile               команды сборки, запуска и демонстраций
.env.example           образец настроек и паролей
gateway/               nginx, TLS и передача запросов в edge
services/edge/         маршрутизация, ACL, WAF
monitor/               метрики, алерты, журналы и консоли
tests/                 проверки доступа и фильтрации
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
windows/               запуск из текущей папки через WSL2 и остановка
docs/windows.md        Windows и WSL2
docs/demo.md           как показать этапы 1–5
docs/final.md          этапы 6–10 и замеры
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
- **Учебный TLS.** Сертификат самоподписанный. Внутренние сети стенда изолированы, межсервисный обмен не шифруется. Лимит WAF хранится в одном процессе edge.
- **Весь стек на одной машине.** Отказ машины останавливает всё.
