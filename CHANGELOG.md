# Changelog

One entry per image release tag (`<haproxy-version>-sec[-r<n>]`, see release-tag.sh); the top one must match it
(checked by the checks workflow).

## 3.4.10-sec-r2

2026-12-21

- The image now carries `/etc/os-release` and the apk records of exactly the Alpine packages whose files it holds
  (musl, OpenSSL, PCRE2, Lua, CA bundle, …). Without them trivy saw no operating system and did not check the
  libraries at all; now they are checked against the Alpine advisories, and packages that are not in the image
  (busybox) are not reported. The test fails if trivy stops seeing them.

## 3.4.10-sec

2026-12-21

- First release: HAProxy 3.4.10 from the official `haproxy:3.4.10-alpine` image (Alpine 3.25), with its libraries
  upgraded at build time, in an image built `FROM scratch`: no shell, no busybox (also gone: busybox
  CVE-2026-124747 of the official image), no package manager; user 99:99.
- `/usr/local/bin/healthcheck`: HTTP GET of a loopback URL for container health checks (Go, static).
- Entry point `haproxy -W -db`, command `-f /usr/local/etc/haproxy/haproxy.cfg`; `SIGUSR1` soft stop, `SIGUSR2`
  reload.
