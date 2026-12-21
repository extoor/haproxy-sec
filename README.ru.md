[English](README.md) | [Українська](README.uk.md) | **Русский**

# haproxy-sec

<p>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml/badge.svg?branch=main" alt="Image"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml/badge.svg" alt="Image scan (trivy)"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml/badge.svg?branch=main" alt="Checks"></a>
  <a href="https://github.com/extoor/haproxy-sec/pkgs/container/haproxy-sec"><img src="https://img.shields.io/badge/ghcr.io-extoor%2Fhaproxy--sec-2496ed?logo=docker&logoColor=white" alt="ghcr.io/extoor/haproxy-sec"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

[HAProxy](https://www.haproxy.org/) из официального образа Alpine, перенесённый в образ, собранный `FROM scratch`:
бинарник `haproxy`, библиотеки, с которыми он слинкован, сертификаты CA и маленькая проверка здоровья. Больше ничего:
нет shell, busybox и менеджера пакетов. Если дыра в HAProxy когда-нибудь позволит выполнить код в контейнере, там не
найдётся ни одного инструмента. Бинарник, возможности и конфигурация те же, что у официального образа.

Образ: `ghcr.io/extoor/haproxy-sec:<версия-haproxy>-sec` (linux/amd64, linux/arm64); вторая сборка той же версии
HAProxy — `-sec-r2` и так далее. Ещё `latest`, `sha-…` и `weekly-<дата>` (пересборка по понедельникам со свежими
библиотеками Alpine). Отслеживается только LTS-ветка из [Dockerfile](Dockerfile) (сейчас 3.4).

## Чем отличается от официального образа

| | официальный `haproxy:<версия>-alpine` | этот образ |
|---|---|---|
| основа | Alpine | `scratch` |
| shell, busybox (`sh`, `wget`, `nc`, …), `apk` | есть | нет |
| библиотеки (OpenSSL, PCRE2, Lua, musl, …) | на день сборки образа | свежие сборки Alpine (`apk upgrade` при сборке) |
| пользователь | `haproxy` (99:99) | тот же, задан в образе |
| проверка здоровья | нет (busybox `wget`, если его использовать) | `/usr/local/bin/healthcheck`, только адреса loopback |
| точка входа | `docker-entrypoint.sh` (shell) | `haproxy -W -db` (master-worker, логи в stdout) |
| известные HIGH / CRITICAL CVE | как опубликовано | нет (иначе сборка падает), проверка каждый день |

Как собирается ([Dockerfile](Dockerfile), [collect.sh](collect.sh)): в официальном образе `apk upgrade`, затем `ldd`
перечисляет, с чем слинкован `haproxy`; бинарник, эти библиотеки, набор CA и записи `passwd` / `group` копируются в
пустой корень, и перед тем как что-то оставить, внутри этого корня (chroot) запускается `haproxy -vv`. Для сканеров
в корень попадают ещё `/etc/os-release` и записи apk ровно тех пакетов, чьи файлы скопированы: trivy тогда проверяет
библиотеки по бюллетеням Alpine (образ без них выглядит как образ без ОС и не проверяется вовсе) и ничего не сообщает о
пакетах, которых в образе нет.

## Использование

```yaml
services:
  haproxy:
    image: ghcr.io/extoor/haproxy-sec:3.4.10-sec   # закрепите и digest: …@sha256:<digest>
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ipc: none
    sysctls:
      net.ipv4.ip_unprivileged_port_start: 80   # порты < 1024 без NET_BIND_SERVICE
    volumes:
      - ./conf:/usr/local/etc/haproxy:ro          # haproxy.cfg и то, что он подключает
    healthcheck:
      test: [CMD, /usr/local/bin/healthcheck, "http://127.0.0.1:8405/healthz"]
    stop_grace_period: 35s
```

И в `haproxy.cfg`:

```
frontend local
    bind 127.0.0.1:8405
    monitor-uri /healthz
```

- **Проверка конфига**: `docker run --rm --network none -v "$PWD/conf:/usr/local/etc/haproxy:ro" --entrypoint
  /usr/local/sbin/haproxy ghcr.io/extoor/haproxy-sec:<тег> -c -f /usr/local/etc/haproxy/haproxy.cfg`.
- **Перезагрузка** без обрыва соединений: `docker kill -s USR2 <контейнер>` (master-worker); `docker stop` шлёт
  `SIGUSR1` (мягкая остановка, открытые соединения сначала заканчиваются, как в официальном образе).
- **Проверка здоровья**: `healthcheck <url>` делает один HTTP GET и выходит с 0 при ответе 2xx, с 1 иначе, с 2 при
  неверном вызове. Принимает только `http://` с IP-адресом loopback (`127.0.0.0/8`, `::1`) и портом: без имён, без
  прокси из окружения, без редиректов, таймаут 3 с, читает не больше 64 КиБ.
- **Переход с официального образа**: точка входа принимает собственные аргументы HAProxy (`-f …`), а не
  `haproxy -f …`; из `CMD`, начинающегося с `haproxy`, это слово нужно убрать. Всё, что использовало `sh` или busybox
  внутри контейнера (проверки здоровья, скрипты), нужно сделать иначе, например проверкой здоровья выше.
- **Stats socket в файле** — только если смонтировать для него каталог с записью: корневая ФС задумана только для
  чтения.

## Обновления

- Dependabot предлагает новые патч-релизы HAProxy и новые digest базовых образов; такие pull request'ы workflow
  образа сливает, когда тест прошёл, и публикует. Новая LTS-ветка — ручная правка строки `FROM`.
- Каждый понедельник образ пересобирается со свежими библиотеками Alpine (`weekly-<дата>`, `latest`).
- Опубликованный `latest` каждый день сканируется trivy (результаты во вкладке Security); новая HIGH / CRITICAL CVE
  делает значок красным.

## Что проверяется при каждой сборке

[`test.yml`](.github/workflows/test.yml): trivy видит Alpine и библиотеки (`musl`, `libssl3`, `libcrypto3`, без `busybox`), нет HIGH / CRITICAL, пользователь 99:99, нет `/bin/sh`, `busybox`,
`wget`, `apk`; `haproxy -c` тестового конфига; проверка здоровья отказывается от адреса не из loopback; затем образ
запускается только для чтения, как 99:99, без capabilities, `/dev/shm` и DNS, отвечает на порту 80, становится
healthy, остаётся healthy после перезагрузки (`SIGUSR2`) и выходит с 0 после мягкой остановки. У проверки здоровья
есть юнит-тесты, `go vet` и `govulncheck` ([`checks.yml`](.github/workflows/checks.yml)).

## Теги релизов

[release-tag.sh](release-tag.sh): версия HAProxy из строки `FROM` в Dockerfile и `REVISION` из
[release.env](release.env) дают `<версия>-sec` (`REVISION=1`) или `<версия>-sec-r<REVISION>`. Верхняя запись
[CHANGELOG.md](CHANGELOG.md) должна быть этим тегом (проверяется в CI). git-тег с тем же именем создаётся при
публикации образа.

## Лицензия

Файлы этого репозитория: [MIT](LICENSE). В образе HAProxy (GPL-2.0-or-later) и библиотеки Alpine под своими
лицензиями, без изменений относительно официального образа; их исходники — исходники официального образа и Alpine
Linux.
