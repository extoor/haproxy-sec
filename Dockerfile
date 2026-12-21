# HAProxy from the official Alpine image, moved into an image built FROM scratch: only the haproxy binary, the shared
# libraries it is linked against (after `apk upgrade`, so they are the current Alpine builds), CA certificates,
# passwd / group entries for the user haproxy (99:99) and a small static health check (./healthcheck, loopback only).
# No shell, no busybox, no package manager: code run through a hole in HAProxy finds no tool to work with.
# The base images are pinned by digest; Dependabot proposes updates (patch releases of the HAProxy LTS branch only).

# Health check: static Go binary, built for the target platform on the build platform (no emulation)
FROM --platform=$BUILDPLATFORM docker.io/library/golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS healthcheck
ARG TARGETOS TARGETARCH VERSION=dev
WORKDIR /src
COPY healthcheck/ ./
RUN CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH \
    go build -trimpath -buildvcs=false -ldflags "-s -w -X main.version=$VERSION" -o /out/healthcheck .

# HAProxy and what it needs at run time, collected under /out
FROM docker.io/library/haproxy:3.4.10-alpine@sha256:eb760ad68bff4bef110822057c299adf13919dcf21bcd4883e16516e8c7f9388 AS haproxy
USER root
COPY collect.sh /usr/local/bin/collect.sh
RUN apk upgrade --no-cache && apk add --no-cache ca-certificates-bundle && sh /usr/local/bin/collect.sh /out

FROM scratch
COPY --from=haproxy /out/ /
COPY --from=healthcheck /out/healthcheck /usr/local/bin/healthcheck
USER 99:99
WORKDIR /var/lib/haproxy
# as the official image: SIGUSR1 = soft stop (open connections end first); reload with SIGUSR2 (master-worker)
STOPSIGNAL SIGUSR1
ENTRYPOINT ["/usr/local/sbin/haproxy", "-W", "-db"]
CMD ["-f", "/usr/local/etc/haproxy/haproxy.cfg"]
