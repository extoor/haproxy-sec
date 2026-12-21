**English** | [Українська](README.uk.md) | [Русский](README.ru.md)

# haproxy-sec

<p>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/image.yml/badge.svg?branch=main" alt="Image"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/scan.yml/badge.svg" alt="Image scan (trivy)"></a>
  <a href="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml?query=branch%3Amain"><img src="https://github.com/extoor/haproxy-sec/actions/workflows/checks.yml/badge.svg?branch=main" alt="Checks"></a>
  <a href="https://github.com/extoor/haproxy-sec/pkgs/container/haproxy-sec"><img src="https://img.shields.io/badge/ghcr.io-extoor%2Fhaproxy--sec-2496ed?logo=docker&logoColor=white" alt="ghcr.io/extoor/haproxy-sec"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="License: MIT"></a>
</p>

[HAProxy](https://www.haproxy.org/) from the official Alpine image, moved into an image built `FROM scratch`: the
`haproxy` binary, the libraries it is linked against, CA certificates and a small health check. Nothing else: no
shell, no busybox, no package manager. If a hole in HAProxy ever lets someone run code in the container, there is no
tool there to work with. Same binary, same features and same configuration as the official image.

Image: `ghcr.io/extoor/haproxy-sec:<haproxy-version>-sec` (linux/amd64, linux/arm64); a second build of the same
HAProxy version is `-sec-r2`, and so on. Also `latest`, `sha-…` and `weekly-<date>` (Monday rebuild with the current
Alpine libraries). Only the LTS branch of the [Dockerfile](Dockerfile) is followed (currently 3.4).

## What differs from the official image

| | official `haproxy:<version>-alpine` | this image |
|---|---|---|
| base | Alpine | `scratch` |
| shell, busybox (`sh`, `wget`, `nc`, …), `apk` | in the image | none |
| libraries (OpenSSL, PCRE2, Lua, musl, …) | of the image's build day | current Alpine builds (`apk upgrade` at build time) |
| user | `haproxy` (99:99) | the same, set in the image |
| health check tool | none (busybox `wget` if you use it) | `/usr/local/bin/healthcheck`, loopback addresses only |
| entry point | `docker-entrypoint.sh` (shell) | `haproxy -W -db` (master-worker, logs to stdout) |
| known HIGH / CRITICAL CVEs | as published | none (build fails otherwise), checked daily |

How it is built ([Dockerfile](Dockerfile), [collect.sh](collect.sh)): in the official image, `apk upgrade`, then
`ldd` lists what `haproxy` is linked against; the binary, those libraries, the CA bundle and `passwd` / `group`
entries are copied into an empty root, and `haproxy -vv` is run inside that root (chroot) before anything is kept.
For scanners the root also gets `/etc/os-release` and the apk records of exactly the packages whose files were copied:
trivy then checks the libraries against the Alpine advisories (an image without them looks like no OS and is not
checked at all), and reports nothing for packages that are not there.

## Use

```yaml
services:
  haproxy:
    image: ghcr.io/extoor/haproxy-sec:3.4.10-sec   # pin the digest too: …@sha256:<digest>
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ipc: none
    sysctls:
      net.ipv4.ip_unprivileged_port_start: 80   # ports < 1024 without NET_BIND_SERVICE
    volumes:
      - ./conf:/usr/local/etc/haproxy:ro          # haproxy.cfg and what it includes
    healthcheck:
      test: [CMD, /usr/local/bin/healthcheck, "http://127.0.0.1:8405/healthz"]
    stop_grace_period: 35s
```

With, in `haproxy.cfg`:

```
frontend local
    bind 127.0.0.1:8405
    monitor-uri /healthz
```

- **Config check**: `docker run --rm --network none -v "$PWD/conf:/usr/local/etc/haproxy:ro" --entrypoint
  /usr/local/sbin/haproxy ghcr.io/extoor/haproxy-sec:<tag> -c -f /usr/local/etc/haproxy/haproxy.cfg`.
- **Reload** without dropping connections: `docker kill -s USR2 <container>` (master-worker); `docker stop` sends
  `SIGUSR1` (soft stop, open connections end first, as in the official image).
- **Health check**: `healthcheck <url>` makes one HTTP GET and exits 0 on a 2xx answer, 1 otherwise, 2 on bad usage.
  It accepts only `http://` URLs whose host is a loopback IP literal (`127.0.0.0/8`, `::1`) with a port: no names,
  no proxy from the environment, no redirects, 3 s timeout, 64 KiB read at most.
- **Coming from the official image**: the entry point takes HAProxy's own arguments (`-f …`), not `haproxy -f …`; a
  `CMD` starting with `haproxy` must drop that word. Anything that used `sh` or busybox inside the container (health
  checks, scripts) needs another way, such as the health check above.
- **No stats socket on a file** unless you mount a writable directory for it: the root file system is meant to be
  read-only.

## Updates

- Dependabot proposes new HAProxy patch releases and new digests of the base images; such pull requests are merged by
  the image workflow once its test passes, then published. A new LTS branch is a manual change of the `FROM` line.
- Every Monday the image is rebuilt with the current Alpine libraries (`weekly-<date>`, `latest`).
- The published `latest` is scanned daily with trivy (results in the Security tab); a new HIGH / CRITICAL CVE turns
  the badge red.

## Checked on every build

[`test.yml`](.github/workflows/test.yml): trivy sees Alpine and the libraries (`musl`, `libssl3`, `libcrypto3`, no `busybox`), no HIGH / CRITICAL, user 99:99, no `/bin/sh`, `busybox`, `wget`,
`apk`; `haproxy -c` of a test config; the health check refuses a non-loopback host; then the image runs read-only, as
99:99, without capabilities, `/dev/shm` and DNS, answers on port 80, turns healthy, stays healthy after a reload
(`SIGUSR2`) and exits 0 after a soft stop. The health check has unit tests, `go vet` and `govulncheck`
([`checks.yml`](.github/workflows/checks.yml)).

## Release tags

[release-tag.sh](release-tag.sh): the HAProxy version from the `FROM` line of the Dockerfile and `REVISION` from
[release.env](release.env) give `<version>-sec` (`REVISION=1`) or `<version>-sec-r<REVISION>`. The top entry of
[CHANGELOG.md](CHANGELOG.md) must be that tag (checked in CI). The git tag of the same name is created when the image
is published.

## License

The files of this repository: [MIT](LICENSE). The image contains HAProxy (GPL-2.0-or-later) and the Alpine libraries
under their own licenses, unchanged from the official image; their sources are those of the official image and of
Alpine Linux.
