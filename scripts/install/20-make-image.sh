#!/bin/bash
# 20-make-image.sh <volume> (macOS): mount the new "Linux" volume, create the
# pre-allocated image file with mkextentfile and save its physical extents.
#
# <volume> is the identifier of the volume created by 10-create-volume.sh
# (e.g. disk14s9). Takes long: the author's 73 GB file needed 1 h 42 min.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.sh
need_macos
[ $# = 1 ] || die "usage: $0 <volume identifier, e.g. disk14s9>"
V=$1
need_blocker
[ -x "$BIN/mkextentfile" ] || die "run ./build-host-tools.sh first"
[ $((IMG_BYTES % 4096)) = 0 ] || die "IMG_BYTES must be a multiple of 4096"
mkdir -p "$WORK"

name=$(diskutil info "$V" | awk -F': *' '/Volume Name:/ { print $2; exit }')
[ "$name" = "$VOLUME_NAME" ] || die "$V is '$name', not '$VOLUME_NAME'"
mount | grep -q " on $MNT " || diskutil mount "$V"
mount | grep -q " on $MNT " || die "$MNT is not mounted"
[ ! -e "$IMG" ] || die "$IMG exists already; delete it only if you are sure no Linux root is in it"
df -k "$MNT" | tail -1
echo "Creating $IMG with $IMG_BYTES bytes."
confirm yes
date
if ! "$BIN/mkextentfile" "$IMG" "$IMG_BYTES" > "$WORK/extents.raw"; then
	echo "mkextentfile failed. Delete the partial file (rm '$IMG') and retry with a"
	echo "smaller IMG_BYTES (multiple of 4096)."
	exit 1
fi
date
cp "$WORK/extents.raw" "$WORK/extents.created"
tail -1 "$WORK/extents.raw"
ls -l "$IMG"
df -k "$MNT" | tail -1
echo
echo "Extents saved to $WORK/extents.raw (device-bound, keep private)."
echo "Next: ./detach.sh, detach the LUN on the iPad, and check that iPadOS still boots."
