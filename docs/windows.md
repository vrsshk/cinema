# Как запустить кинотеатр на Windows

## На компьютере с уже подготовленной ВМ

1. В проводнике откройте `D:\bvs\cinema\windows\Cinema.cmd`. Подождите, пока появится строка Ready. При холодном запуске загрузка Debian, Docker и ELK занимает несколько минут.
2. Скрипт откроет окно Chrome или Edge с адресом https://127.0.0.1:8443/. В нём используется отдельный профиль. Доверие ограничено ключом сертификата, полученным через SSH от подготовленной ВМ. В системное хранилище Windows сертификаты не добавляются. В другом браузере самоподписанный сертификат может вызвать предупреждение.
3. В открытом терминале выполните `sudo grep ^ADMIN_PASSWORD= .env`. В приложение войдите как `admin@cinema.local`, в Grafana, Prometheus, Alertmanager, Kibana и статистику HAProxy как `admin`. RabbitMQ использует свои RABBITMQ_USER и RABBITMQ_PASSWORD. Не выводите секреты на проектор.
4. Введите имя, выберите сеанс и место, оформите бронь и оплатите её. Тестовые платежи не списывают деньги. Кнопка «Обновить билеты» перечитает данные. Все обращения с одного адреса, включая файлы страницы, попадают в лимит 10 запросов за 60 секунд. Если получили 429, дождитесь свободного окна без перезагрузок страницы.
5. Для демонстрации откройте [подробный план этапов 1–5](demo.md) и [этапы 6–10](final.md). Команды в терминале этой ВМ начинайте с sudo, например `sudo make status`.
6. Завершите через `sudo make down && sudo poweroff` или запустите `windows\Stop.cmd`. Закрытие браузера оставляет стенд включённым. Тома сохраняются.

ВМ cinema-check-01a2804e находится в VirtualBox. Ключ SSH, known_hosts и диск лежат в локальной папке work рядом с outputs. Не перемещайте эту папку и не включайте её в архив. Windows подключается к 127.0.0.1:22617. Порты 8443, 3000, 9090, 9093, 5601, 7000 и 15672 проксируются только на loopback.

Приложение запускается из копии в ~/project внутри ВМ. После изменения исходников на D обновляйте эту копию перед сборкой. ВМ, пароль и ключи в Git не входят. Для нового компьютера используйте следующий способ.

## С нуля на Windows 11 с WSL2

Этот вариант не требует подготовленной ВМ. Не запускайте обе версии одновременно. Нужна аппаратная виртуализация. Оставьте для Linux около 10 ГБ ОЗУ и 20 ГБ на диске. В PowerShell от администратора выполните

```powershell
wsl --install -d Ubuntu-24.04
```

Перезагрузите компьютер, если этого потребует Windows. Откройте Ubuntu и создайте пользователя. Проверьте в PowerShell командой `wsl -l -v`, что используется версия 2. Для доступа к iptables нужен Docker Engine в самой Ubuntu. Если используется Docker Desktop, отключите его интеграцию именно для этой Ubuntu, чтобы команды не попали в другой Docker daemon.

В Ubuntu выполните

```bash
sudo apt update
sudo apt install -y git make curl openssl python3 iptables kmod unzip docker.io docker-compose-v2 docker-buildx podman netavark catatonit
sudo service docker start
sudo docker version
sudo docker compose version
```

Нужен Compose не ниже 2.33.1 для gw_priority. Если пакет дистрибутива старее, используйте [инструкцию Docker для Ubuntu](https://docs.docker.com/engine/install/ubuntu/). Проверьте `sudo docker buildx version`. Устанавливать Docker Desktop дополнительно не нужно.

Скопируйте код в файловую систему Linux. На этом компьютере для этого есть локальная ветка со всеми изменениями. Клон GitHub main содержит только исходную предзащиту.

```bash
git clone --no-hardlinks --branch codex/defense-v2 /mnt/d/bvs/cinema ~/cinema
cd ~/cinema
```

На другом ПК вместо клонирования распакуйте архив с доработками. Например, для архива в D:\bvs выполните

```bash
unzip /mnt/d/bvs/cinema-defense.zip -d ~
cd ~/cinema
chmod +x scripts/*.sh
```

Для обоих способов следующие команды одинаковы

```bash
make env
sudo docker compose config -q
sudo make build
sudo make up
sudo make fw-apply
sudo make fw-test
sudo make monitor-check
```

Откройте https://localhost:8443/ в Windows. В Ubuntu проверьте `curl --cacert tls/server.crt https://localhost:8443/hello`. Сверьте SHA-256 с `openssl x509 -in tls/server.crt -noout -fingerprint -sha256`. Не отключайте проверку TLS глобально. Для повторного запуска используйте `sudo make start` и `sudo make fw-apply`.

В отдельных ядрах WSL2 модуль br_netfilter недоступен. Если `sudo make fw-test` пропускает запрещённые пакеты внутри сети Docker, показывайте этап 4 в подготовленной ВМ с обычным ядром Linux. Все этапы текущей версии проверялись в VirtualBox, исходная предзащита работала в WSL2.

## Если страница не открывается

- Нет соединения. В PowerShell выполните `Test-NetConnection 127.0.0.1 -Port 8443`. Для VirtualBox запустите Cinema.cmd и проверьте сообщение Ready. Если открыт старый терминал с отдельным SSH-туннелем, закройте его до нового запуска.
- Появилась ошибка сертификата после ротации. Перезапустите Cinema.cmd, чтобы получить текущий ключ для отдельного профиля.
- Нет афиши. В терминале Linux выполните `sudo docker compose ps -a`, затем `sudo docker compose logs --tail=40 edge balance catalog booking`.
- Ошибка «No such file or directory» при наличии скрипта. Проверьте LF и права на исполнение. Для распакованного архива выполните `chmod +x scripts/*.sh`. Правила LF закреплены в .gitattributes.
