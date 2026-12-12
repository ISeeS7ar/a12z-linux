#!/usr/bin/env bash
# deps.sh: clone the pinned upstream trees into build/ and patch m1n1.
#
#   build/badapple       kieroid/badapple: iboot-image4-patch.py and the
#                        dt-bindings headers under include/ used by the DTS
#   build/hoolock-docs   HoolockLinux/docs: config_16k (kernel config base) and
#                        binaries/im4m/0x8015.im4m (filler manifest)
#   build/linux-apfs-rw  linux-apfs/linux-apfs-rw, built into the kernel as fs/apfs
#   build/m1n1           HoolockLinux/m1n1 at m1n1/BASE plus m1n1/patches
#   build/avd-fw         AsahiLinux/avd-fw at avd-fw/BASE plus avd-fw/patches
#                        (video decoder firmware source, built by build-avd-fw.sh)
#
# The kernel tree is not cloned here: build-kernel.sh clones it into the
# case-sensitive Docker volume. Mesa is cloned by build-mesa.sh.
# Runs on the host; needs git. Safe to re-run.
set -euo pipefail
. "$(dirname "$0")/env.sh"

command -v git >/dev/null || die "git is required"
mkdir -p "$BUILD_DIR"

log "badapple $BADAPPLE_REV"
fetch_pinned "$BUILD_DIR/badapple" "$BADAPPLE_URL" "$BADAPPLE_REV"
log "hoolock-docs $HOOLOCK_DOCS_REV"
fetch_pinned "$BUILD_DIR/hoolock-docs" "$HOOLOCK_DOCS_URL" "$HOOLOCK_DOCS_REV"
log "linux-apfs-rw $APFS_REV"
fetch_pinned "$BUILD_DIR/linux-apfs-rw" "$APFS_URL" "$APFS_REV"

M1N1_URL=$(base_field "$REPO/m1n1/BASE" repository)
M1N1_REV=$(base_field "$REPO/m1n1/BASE" commit)
[ -n "$M1N1_URL" ] && [ -n "$M1N1_REV" ] || die "cannot parse m1n1/BASE"
log "m1n1 $M1N1_REV"
fetch_pinned "$BUILD_DIR/m1n1" "$M1N1_URL" "$M1N1_REV"
apply_stack "$BUILD_DIR/m1n1" "$REPO/m1n1/patches" m1n1

AVD_URL=$(base_field "$REPO/avd-fw/BASE" repository)
AVD_REV=$(base_field "$REPO/avd-fw/BASE" commit)
[ -n "$AVD_URL" ] && [ -n "$AVD_REV" ] || die "cannot parse avd-fw/BASE"
log "avd-fw $AVD_REV"
fetch_pinned "$BUILD_DIR/avd-fw" "$AVD_URL" "$AVD_REV"
apply_stack "$BUILD_DIR/avd-fw" "$REPO/avd-fw/patches" avd-fw

for f in "$BUILD_DIR/badapple/tools/iboot-image4-patch.py" \
	"$BUILD_DIR/badapple/include" \
	"$BUILD_DIR/hoolock-docs/config_16k" \
	"$BUILD_DIR/hoolock-docs/binaries/im4m/0x8015.im4m" \
	"$BUILD_DIR/linux-apfs-rw/Makefile" \
	"$BUILD_DIR/avd-fw/src/hw/tunables/tunables_v2clover.h"; do
	[ -e "$f" ] || die "expected $f after cloning"
done
log "dependencies ready in $BUILD_DIR"
