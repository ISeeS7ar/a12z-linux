#!/usr/bin/env bash
# build-avd-fw.sh: build the video decoder (AVD) CM3 firmware that is linked
# into the kernel image through CONFIG_EXTRA_FIRMWARE.
#
# This is not Apple firmware: it is Asahi Linux's open avd-fw (avd-fw/BASE)
# with the A12Z "Clover" patch (avd-fw/patches) (its tunables table was derived from the
# behaviour of Apple's firmware, see docs/04-building.md). The build is the
# Clover variant of hardware version 2 with clang, as its meson.build does,
# with H.264, HEVC and VP9 enabled.
#
# Variables:
#   AVD_FW_SRC   avd-fw source tree at avd-fw/BASE with avd-fw/patches applied
#                (default: build/avd-fw, prepared by deps.sh; host path,
#                mounted read-only)
#
# Output: out/avd-fw/apple/avd-fw-v2-clover.bin (0x8000 bytes). build-kernel.sh
# uses out/avd-fw as AVD_FW_DIR by default.
set -euo pipefail
. "$(dirname "$0")/env.sh"

if ! in_container; then
	AVD_FW_SRC=${AVD_FW_SRC:-$BUILD_DIR/avd-fw}
	[ -f "$AVD_FW_SRC/avd-cm3.ld" ] ||
		die "$AVD_FW_SRC is not an avd-fw source tree: run deps.sh first or set AVD_FW_SRC"
	if [ "$AVD_FW_SRC" = "$BUILD_DIR/avd-fw" ]; then
		[ "$(cat "$AVD_FW_SRC/.a12z-patches" 2>/dev/null)" = "$(patch_stamp "$REPO/avd-fw/patches")" ] ||
			die "build/avd-fw is not patched with the current avd-fw/patches: run deps.sh"
	fi
	exec "$DOCKER" run --rm --platform "$PLATFORM" -e A12Z_IN_CONTAINER=1 \
		-v "$REPO":/work -v "$(cd "$AVD_FW_SRC" && pwd)":/avd-fw-src:ro -w /work \
		"$BUILDER_IMAGE" /work/scripts/build/build-avd-fw.sh
fi

F=/avd-fw-src
B=$(mktemp -d)
V=c870554-a12z
cat > "$B/config.h" <<EOC
#define AVD_FW_VERSION "$V"
#define AVD_FW_LICENSE "MIT"
#define AVD_ENABLE_CODEC_H264 1
#define AVD_ENABLE_CODEC_H265 1
#define AVD_ENABLE_CODEC_VP9 1
#define AVD_ENABLE_CODEC_AV1 0
EOC
clang --target=arm-none-eabi -mcpu=cortex-m3 -mthumb -nostdlib -ffreestanding -fno-unwind-tables -fno-asynchronous-unwind-tables -std=c11 -O2 -I"$B" \
	-DAVD_VER=2 -DAVD_TIER=0 -DAVD_CLOVER=1 '-DAVD_TARGET="avd-fw-v2-clover"' \
	$F/src/avd.c $F/src/config.c $F/src/irq.c $F/src/util.c -fuse-ld=lld -Wl,-T,$F/avd-cm3.ld -o "$B/fw.elf"
# the vector table has to be the first thing in the image (an .ARM.exidx
# section would go in front of it; the Clover patch discards it in avd-cm3.ld)
llvm-objdump -h "$B/fw.elf" | grep -q " .vectors .* 00000000 " || die "vector table is not at 0 (is the Clover patch applied?)"
O=$OUT_DIR/avd-fw/apple
mkdir -p "$O"
llvm-objcopy -O binary --strip-debug --pad-to=0x8000 "$B/fw.elf" "$O/avd-fw-v2-clover.bin"
rm -rf "$B"
[ "$(wc -c < "$O/avd-fw-v2-clover.bin")" = 32768 ] || die "avd-fw-v2-clover.bin is not 0x8000 bytes"
sha256sum "$O/avd-fw-v2-clover.bin"
log "avd-fw done"
