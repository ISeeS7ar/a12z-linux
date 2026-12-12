#!/usr/bin/env bash
# build-kernel.sh: build the kernel Image.gz in the a12z-builder container.
#
#   1. clone HoolockLinux/linux at the commit in linux/BASE into the Docker
#      volume a12z-src (mounted at /src), if not there yet
#   2. apply linux/patches/linux-*.patch in name order (git apply); abort on
#      the first patch that does not apply
#   3. copy linux-apfs-rw into fs/apfs and hook it into Kconfig/Makefile
#   4. .config = hoolock-docs/config_16k merged with linux/config.fragment,
#      then make LLVM=1 ARCH=arm64 olddefconfig; Image.gz dtbs
#
# Outputs: out/kernel/Image.gz, out/kernel/kernel.config, out/kernel/kernel.version
#
# Variables:
#   AVD_FW_DIR  directory that contains apple/avd-fw-v2-clover.bin, the video
#               decoder firmware linked into the kernel through
#               CONFIG_EXTRA_FIRMWARE (default: out/avd-fw, written by
#               build-avd-fw.sh). Host path; mounted read-only.
#   JOBS        parallel make jobs (default: nproc in the container)
set -euo pipefail
. "$(dirname "$0")/env.sh"

if ! in_container; then
	AVD_FW_DIR=${AVD_FW_DIR:-$OUT_DIR/avd-fw}
	[ -f "$AVD_FW_DIR/apple/avd-fw-v2-clover.bin" ] ||
		die "$AVD_FW_DIR/apple/avd-fw-v2-clover.bin is missing: run build-avd-fw.sh or set AVD_FW_DIR (see docs/04-building.md)"
	[ -e "$BUILD_DIR/hoolock-docs/config_16k" ] || die "run deps.sh first"
	AVD_FW_DIR=$(cd "$AVD_FW_DIR" && pwd)
	"$DOCKER" volume inspect "$KSRC_VOLUME" >/dev/null 2>&1 || "$DOCKER" volume create "$KSRC_VOLUME" >/dev/null
	exec "$DOCKER" run --rm --platform "$PLATFORM" \
		-e A12Z_IN_CONTAINER=1 -e AVD_FW_DIR=/avd-fw -e JOBS="${JOBS:-}" \
		-v "$KSRC_VOLUME":/src -v "$REPO":/work -v "$AVD_FW_DIR":/avd-fw:ro \
		-w /work "$BUILDER_IMAGE" /work/scripts/build/build-kernel.sh
fi

KURL=$(base_field "$REPO/linux/BASE" repository)
KREV=$(base_field "$REPO/linux/BASE" commit)
[ -n "$KURL" ] && [ -n "$KREV" ] || die "cannot parse linux/BASE"
JOBS=${JOBS:-$(nproc)}
APFS=$BUILD_DIR/linux-apfs-rw
K=/src/linux

log "kernel tree $KURL $KREV"
fetch_pinned "$K" "$KURL" "$KREV"
apply_stack "$K" "$REPO/linux/patches" linux
cd "$K"

# linux-apfs-rw (out of tree) built in as fs/apfs
[ -f "$APFS/Makefile" ] || die "$APFS missing: run deps.sh first"
rm -rf fs/apfs && mkdir fs/apfs
cp -r "$APFS"/*.c "$APFS"/*.h "$APFS"/lzfse fs/apfs/
# linux-apfs-rw's own Makefile generates version.h from git; do the same here
printf '#define GIT_COMMIT\t"g%s"\n' "$(git -c safe.directory='*' -C "$APFS" rev-parse --short=7 HEAD)" > fs/apfs/version.h
sed -n '/^obj-m/,/xfield.o/p' "$APFS/Makefile" | sed 's/obj-m = apfs.o/obj-$(CONFIG_APFS_FS) += apfs.o/' > fs/apfs/Makefile
printf 'config APFS_FS\n\ttristate "Apple file system support (linux-apfs-rw)"\n\tselect BUFFER_HEAD\n\tselect CRC32\n\tselect CRYPTO_CRC32C\n' > fs/apfs/Kconfig
grep -q fs/apfs/Kconfig fs/Kconfig || sed -i 's|source "fs/ext4/Kconfig"|source "fs/ext4/Kconfig"\nsource "fs/apfs/Kconfig"|' fs/Kconfig
grep -q 'apfs/' fs/Makefile || echo 'obj-$(CONFIG_APFS_FS) += apfs/' >> fs/Makefile
grep -q 'apfs/' fs/Makefile || die "fs/apfs was not hooked into fs/Makefile"
grep -q fs/apfs/Kconfig fs/Kconfig || die "fs/apfs was not hooked into fs/Kconfig"
echo "apfs: linux-apfs-rw $(cut -f2 fs/apfs/version.h)"

# The fragment names the firmware directory the author used; point it at
# $AVD_FW_DIR instead, everything else is merged unchanged.
[ -f "$AVD_FW_DIR/apple/avd-fw-v2-clover.bin" ] || die "$AVD_FW_DIR/apple/avd-fw-v2-clover.bin missing"
FRAG=$(mktemp)
sed "s|^CONFIG_EXTRA_FIRMWARE_DIR=.*|CONFIG_EXTRA_FIRMWARE_DIR=\"$AVD_FW_DIR\"|" "$REPO/linux/config.fragment" > "$FRAG"
cp "$BUILD_DIR/hoolock-docs/config_16k" .config
./scripts/kconfig/merge_config.sh -m .config "$FRAG" >/dev/null
rm -f "$FRAG"
make LLVM=1 ARCH=arm64 olddefconfig >/dev/null
grep -qx "CONFIG_EXTRA_FIRMWARE_DIR=\"$AVD_FW_DIR\"" .config || die "CONFIG_EXTRA_FIRMWARE_DIR did not survive olddefconfig"
make LLVM=1 ARCH=arm64 -j"$JOBS" Image.gz dtbs

O=$OUT_DIR/kernel
rm -rf "$O" && mkdir -p "$O"
# modules, if the config has any (it has none by default)
if grep -q '=m$' .config; then
	make LLVM=1 ARCH=arm64 -j"$JOBS" modules
	mkdir -p "$O/modules"
	find . -name '*.ko' -exec cp {} "$O/modules/" \;
	ls "$O/modules"
fi
cp arch/arm64/boot/Image.gz "$O/Image.gz"
cp .config "$O/kernel.config"
git log --oneline -1 > "$O/kernel.version"
cat .a12z-patches > "$O/patch-stack.sha256"
log "kernel done: $(cat "$O/kernel.version")"
