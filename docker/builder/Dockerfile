# a12z-builder: kernel, m1n1, AVD firmware, device tree, initramfs.
#   docker build --platform linux/arm64 -t a12z-builder docker/builder
# Must be an arm64 image: the initramfs takes the static busybox from here.
FROM debian:trixie
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential clang lld llvm flex bison bc libssl-dev libelf-dev \
    device-tree-compiler python3 python3-pip python3-venv python3-construct \
    git curl ca-certificates cpio kmod rsync xz-utils zstd gzip lz4 file \
    pkg-config libncurses-dev u-boot-tools && rm -rf /var/lib/apt/lists/*
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable \
    && rustup component add rust-src \
    && rustup target add aarch64-unknown-none-softfloat && chmod -R a+rwX /opt/rustup /opt/cargo
WORKDIR /work
# static busybox for the initramfs (the container is arm64, so it is aarch64)
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    busybox-static && rm -rf /var/lib/apt/lists/*
