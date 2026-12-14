#!/usr/bin/env bash
# build-m1n1.sh: build m1n1 (patched by deps.sh) in the a12z-builder container.
#
#   make RELEASE=1 CHAINLOADING=1 USE_CLANG=1 BUILDSTD=1 ARCH=aarch64-none-elf
#
# Outputs (used by pack.sh):
#   build/m1n1/build/m1n1-idevice.macho   the payload iBoot boots as a kernelcache
#   build/m1n1/build/monitor-stub.macho   packed with --extra into the kernelcache
# Copies of both plus their hashes go to out/m1n1/.
set -euo pipefail
. "$(dirname "$0")/env.sh"

if ! in_container; then
	[ -f "$BUILD_DIR/m1n1/.a12z-patches" ] || die "build/m1n1 is not patched: run deps.sh first"
	exec "$DOCKER" run --rm --platform "$PLATFORM" -e A12Z_IN_CONTAINER=1 -e JOBS="${JOBS:-}" \
		-v "$REPO":/work -w /work "$BUILDER_IMAGE" /work/scripts/build/build-m1n1.sh
fi

# the patched tree must still be the one deps.sh produced
[ "$(cat "$BUILD_DIR/m1n1/.a12z-patches")" = "$(patch_stamp "$REPO/m1n1/patches")" ] ||
	die "m1n1/patches changed since build/m1n1 was patched: run deps.sh again"

cd "$BUILD_DIR/m1n1"
# aarch64-none-elf, not aarch64-linux-gnu: with the Linux target clang emits
# calls to outline atomics (__aarch64_ldset8_acq ...) that nothing provides,
# and a clean build fails at link time.
make RELEASE=1 CHAINLOADING=1 USE_CLANG=1 BUILDSTD=1 ARCH=aarch64-none-elf -j"${JOBS:-$(nproc)}"

O=$OUT_DIR/m1n1
rm -rf "$O" && mkdir -p "$O"
for f in m1n1-idevice.macho m1n1.bin monitor-stub.macho; do
	[ -f "build/$f" ] || die "m1n1 build did not produce build/$f"
	cp "build/$f" "$O/$f"
done
git -c safe.directory='*' -C "$BUILD_DIR/m1n1" rev-parse HEAD > "$O/m1n1.base"
cp .a12z-patches "$O/patch-stack.sha256"
(cd "$O" && sha256 m1n1-idevice.macho m1n1.bin monitor-stub.macho)
log "m1n1 done"
