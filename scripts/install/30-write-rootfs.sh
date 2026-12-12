#!/bin/bash
# 30-write-rootfs.sh <rootfs.ext4> [store bytes|auto] (macOS): write the ext4
# image into the image file, check that APFS did not move any block, read it
# back, and write the extent file for the initramfs.
#
# Follows the author's tools/run484-write.sh. Before: LUN attached
# read-write, da_block_mount running with ALLOW_VOLNAME=Linux, the volume
# mounted at /Volumes/Linux, $WORK/extents.raw from 20-make-image.sh.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.sh
need_macos
[ $# -ge 1 ] || die "usage: $0 <rootfs.ext4> [store bytes|auto]"
SRC=$1; STORE=${2:-auto}
need_blocker
[ -x "$BIN/mkextentfile" ] || die "run ./build-host-tools.sh first"
[ -f "$SRC" ] || die "no $SRC"
[ -f "$IMG" ] || die "no $IMG (is the volume mounted?)"
[ -f "$WORK/extents.raw" ] || die "no $WORK/extents.raw from 20-make-image.sh"
[ "$(xxd -s 1080 -l 2 -p "$SRC")" = 53ef ] || die "$SRC is not an ext4 image"
src_size=$(stat -f %z "$SRC"); img_size=$(stat -f %z "$IMG")
[ $((src_size % 1048576)) = 0 ] || die "the ext4 image size must be a multiple of 1 MiB"
[ "$src_size" -le "$img_size" ] || die "the ext4 image is larger than $IMG"
N=$((src_size / 1048576))

# the extents must still be the ones dumped at creation
"$BIN/mkextentfile" "$IMG" > "$WORK/extents.before-write"
cmp -s <(grep '^ext ' "$WORK/extents.raw") <(grep '^ext ' "$WORK/extents.before-write") ||
	die "the extents of $IMG changed since 20-make-image.sh: stop and investigate"

echo "Writing $N MiB of $SRC into $IMG (the author: 4 GiB in 370 s)."
confirm yes
date
# no conv=sparse: every block of the ext4 must land, so no stale marker
# survives inside the file system
dd if="$SRC" of="$IMG" bs=1m count="$N" conv=notrunc
"$BIN/mkextentfile" "$IMG" > "$WORK/extents.after-write"
"$PYTHON" -c "import fcntl,os,sys; fd=os.open(sys.argv[1],os.O_RDONLY); fcntl.fcntl(fd,51); print('F_FULLFSYNC ok')" "$IMG"
date
cmp -s <(grep '^ext ' "$WORK/extents.raw") <(grep '^ext ' "$WORK/extents.after-write") ||
	die "the extents changed while writing: do NOT boot Linux from this; investigate"
echo "extents unchanged"

# read back; purge the cache first so the bytes come over USB
sudo -n purge 2>/dev/null || echo "note: could not purge the cache (needs sudo), the read-back may come from RAM"
a=$(dd if="$IMG" bs=1m count="$N" 2>/dev/null | shasum -a 256 | cut -c1-64)
b=$(shasum -a 256 "$SRC" | cut -c1-64)
echo "readback $a"; echo "image    $b"
[ "$a" = "$b" ] || die "read-back differs"
echo READBACK_OK

./mkextents.sh "$WORK/extents.after-write" "$SRC" "$STORE" "$WORK/a12z-root.extents"
echo
echo "Next: ./detach.sh, detach the LUN on the iPad, copy $WORK/a12z-root.extents"
echo "to where pack.sh expects it (rootfs/out/a12z-root.extents) and pack the boot set."
