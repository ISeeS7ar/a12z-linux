# a12z-mesa-builder: native arm64 Debian 13 build environment for Mesa (asahi/G11).
#   docker build --platform linux/arm64 -t a12z-mesa-builder docker/mesa
FROM debian:trixie
RUN sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/debian.sources && \
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git ca-certificates ccache && \
    DEBIAN_FRONTEND=noninteractive apt-get build-dep -y --no-install-recommends mesa && \
    rm -rf /var/lib/apt/lists/*
