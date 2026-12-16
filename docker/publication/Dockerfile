# Official publication CI image (root ADR 0677).
# Base image is pinned by digest; run as non-privileged user with /book (ro) and /out (rw).
FROM debian:stable-slim@sha256:fbfb4059d2127120aa05b6e6064523d2102552f0cf0026ddf0701c12f1f8f3e0

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 golem \
    && useradd --uid 10001 --gid 10001 --create-home --shell /bin/sh golem \
    && mkdir -p /book /out /work \
    && chown golem:golem /out /work

COPY golem /usr/local/bin/golem
COPY scripts/publication/run.sh /usr/local/bin/golem-publication-run
RUN chmod 0755 /usr/local/bin/golem /usr/local/bin/golem-publication-run

WORKDIR /work
USER golem

ENTRYPOINT ["/usr/local/bin/golem-publication-run"]
