[English](README.md) | **Українська** | [Русский](README.ru.md)

# haproxy-sec

<p>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml/badge.svg?branch=main" alt="Image"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml/badge.svg" alt="Image scan (trivy)"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml/badge.svg?branch=main" alt="Checks"></a>
  <a href="https://github.com/extoor/haproxy-sec/pkgs/container/haproxy-sec"><img src="https://img.shields.io/badge/ghcr.io-extoor%2Fhaproxy--sec-2496ed?logo=docker&logoColor=white" alt="ghcr.io/extoor/haproxy-sec"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

[HAProxy](https://www.haproxy.org/) з офіційного образу Alpine, перенесений в образ, зібраний `FROM scratch`: бінарник
`haproxy`, бібліотеки, з якими він злінкований, сертифікати CA і невелика перевірка здоров'я. Більше нічого: немає
shell, busybox і менеджера пакетів. Якщо діра в HAProxy колись дозволить виконати код у контейнері, там не знайдеться
жодного інструмента. Бінарник, можливості й конфігурація ті самі, що в офіційного образу.

Образ: `ghcr.io/extoor/haproxy-sec:<версія-haproxy>-sec` (linux/amd64, linux/arm64); друга збірка тієї самої версії
HAProxy — `-sec-r2` і так далі. Ще `latest`, `sha-…` і `weekly-<дата>` (перезбірка щопонеділка зі свіжими
бібліотеками Alpine). Відстежується лише LTS-гілка з [Dockerfile](Dockerfile) (зараз 3.4).

## Чим відрізняється від офіційного образу

| | офіційний `haproxy:<версія>-alpine` | цей образ |
|---|---|---|
| основа | Alpine | `scratch` |
| shell, busybox (`sh`, `wget`, `nc`, …), `apk` | є | немає |
| бібліотеки (OpenSSL, PCRE2, Lua, musl, …) | на день збірки образу | свіжі збірки Alpine (`apk upgrade` під час збірки) |
| користувач | `haproxy` (99:99) | той самий, заданий в образі |
| перевірка здоров'я | немає (busybox `wget`, якщо його використовувати) | `/usr/local/bin/healthcheck`, лише адреси loopback |
| точка входу | `docker-entrypoint.sh` (shell) | `haproxy -W -db` (master-worker, логи в stdout) |
| відомі HIGH / CRITICAL CVE | як опубліковано | немає (інакше збірка падає), перевірка щодня |

Як збирається ([Dockerfile](Dockerfile), [collect.sh](collect.sh)): в офіційному образі `apk upgrade`, потім `ldd`
перелічує, з чим злінкований `haproxy`; бінарник, ці бібліотеки, набір CA та записи `passwd` / `group` копіюються в
порожній корінь, і перш ніж щось залишити, всередині цього кореня (chroot) запускається `haproxy -vv`. Для сканерів у
корінь потрапляють ще `/etc/os-release` і записи apk саме тих пакетів, чиї файли скопійовано: trivy тоді перевіряє
бібліотеки за бюлетенями Alpine (образ без них виглядає як образ без ОС і не перевіряється взагалі) і нічого не
повідомляє про пакети, яких в образі немає.

## Використання

```yaml
services:
  haproxy:
    image: ghcr.io/extoor/haproxy-sec:3.4.10-sec   # закріпіть і digest: …@sha256:<digest>
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ipc: none
    sysctls:
      net.ipv4.ip_unprivileged_port_start: 80   # порти < 1024 без NET_BIND_SERVICE
    volumes:
      - ./conf:/usr/local/etc/haproxy:ro          # haproxy.cfg і те, що він підключає
    healthcheck:
      test: [CMD, /usr/local/bin/healthcheck, "http://127.0.0.1:8405/healthz"]
    stop_grace_period: 35s
```

І в `haproxy.cfg`:

```
frontend local
    bind 127.0.0.1:8405
    monitor-uri /healthz
```

- **Перевірка конфігу**: `docker run --rm --network none -v "$PWD/conf:/usr/local/etc/haproxy:ro" --entrypoint
  /usr/local/sbin/haproxy ghcr.io/extoor/haproxy-sec:<тег> -c -f /usr/local/etc/haproxy/haproxy.cfg`.
- **Перезавантаження** без обриву з'єднань: `docker kill -s USR2 <контейнер>` (master-worker); `docker stop` надсилає
  `SIGUSR1` (м'яка зупинка, відкриті з'єднання спершу завершуються, як в офіційному образі).
- **Перевірка здоров'я**: `healthcheck <url>` робить один HTTP GET і виходить з 0 при відповіді 2xx, з 1 інакше, з 2
  при неправильному виклику. Приймає лише `http://` з IP-адресою loopback (`127.0.0.0/8`, `::1`) і портом: без імен,
  без проксі з оточення, без редиректів, таймаут 3 с, читає не більше 64 КіБ.
- **Перехід з офіційного образу**: точка входу приймає власні аргументи HAProxy (`-f …`), а не `haproxy -f …`; з
  `CMD`, що починається з `haproxy`, це слово треба прибрати. Усе, що використовувало `sh` або busybox у контейнері
  (перевірки здоров'я, скрипти), треба зробити інакше, наприклад перевіркою здоров'я вище.
- **Stats socket у файлі** — лише якщо змонтувати для нього каталог із записом: коренева ФС задумана лише для читання.

## Оновлення

- Dependabot пропонує нові патч-релізи HAProxy і нові digest базових образів; такі pull request'и workflow образу
  зливає, коли тест пройшов, і публікує. Нова LTS-гілка — ручна правка рядка `FROM`.
- Щопонеділка образ перезбирається зі свіжими бібліотеками Alpine (`weekly-<дата>`, `latest`).
- Опублікований `latest` щодня сканується trivy (результати у вкладці Security); нова HIGH / CRITICAL CVE робить значок
  червоним.

## Що перевіряється під час кожної збірки

[`test.yml`](.github/workflows/test.yml): trivy бачить Alpine і бібліотеки (`musl`, `libssl3`, `libcrypto3`, без `busybox`), немає HIGH / CRITICAL, користувач 99:99, немає `/bin/sh`,
`busybox`, `wget`, `apk`; `haproxy -c` тестового конфігу; перевірка здоров'я відмовляє адресі не з loopback; потім
образ запускається лише для читання, як 99:99, без capabilities, `/dev/shm` і DNS, відповідає на порту 80, стає
healthy, лишається healthy після перезавантаження (`SIGUSR2`) і виходить з 0 після м'якої зупинки. Перевірка здоров'я
має юніт-тести, `go vet` і `govulncheck` ([`checks.yml`](.github/workflows/checks.yml)).

## Теги релізів

[release-tag.sh](release-tag.sh): версія HAProxy з рядка `FROM` у Dockerfile і `REVISION` з [release.env](release.env)
дають `<версія>-sec` (`REVISION=1`) або `<версія>-sec-r<REVISION>`. Верхній запис [CHANGELOG.md](CHANGELOG.md) має бути
цим тегом (перевіряється в CI). git-тег з тією самою назвою створюється під час публікації образу.

## Ліцензія

Файли цього репозиторію: [MIT](LICENSE). В образі HAProxy (GPL-2.0-or-later) і бібліотеки Alpine під власними
ліцензіями, без змін щодо офіційного образу; їхні сирці — сирці офіційного образу та Alpine Linux.
