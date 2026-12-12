#!/bin/bash
# 10-create-volume.sh <container> (macOS): add the unencrypted APFS volume
# "Linux" with a fixed reserve and quota to the iPadOS APFS container.
#
# <container> is the synthesized APFS container disk of the iPad as macOS shows
# it, e.g. disk14 (find it with: diskutil apfs list). Never guess it.
#
# Before: the iPad runs the diagnostic initramfs, its whole NVMe namespace is
# attached read-WRITE to this Mac over the USB mass-storage gadget, and
# da_block_mount runs with ALLOW_VOLNAME=Linux (docs/05-storage.md, steps 1-4).
#
# This writes to the iPad's APFS container. The author did exactly this once
# from macOS 26.5.1 against an iPadOS 27.2.1 container, and iPadOS
# kept booting. Make a backup of the iPad first.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.sh
need_macos
[ $# = 1 ] || die "usage: $0 <container disk, e.g. disk14>"
C=$1
case "$C" in disk[0-9]*) ;; *) die "'$C' is not a disk identifier" ;; esac
need_blocker
mkdir -p "$WORK"
LOG=$WORK/10-create-volume.log

diskutil apfs list "$C" | tee "$WORK/apfs-before.txt"
if diskutil apfs list "$C" | grep -q "Name:[[:space:]]*$VOLUME_NAME[[:space:]]*("; then
	die "the container already has a volume named $VOLUME_NAME"
fi
echo
echo "Check the listing above: it must be the iPad (about the size of its storage,"
echo "with the iPadOS System/Data volumes), not a disk of this Mac."
echo
# A read-only check of the container before writing. The author intended
# this step but it did not actually run in RUN483. macOS may report errors on
# volumes whose APFS version is newer than its own (the author saw -69808 on
# the System/Hardware volumes); read the output before you go on.
echo "== fsck_apfs -n /dev/r$C (read-only, information only)"
fsck_apfs -n "/dev/r$C" 2>&1 | tee "$WORK/fsck-before.txt" || true
echo
echo "About to run:"
echo "  diskutil apfs addVolume $C APFS $VOLUME_NAME -reserve $VOLUME_RESERVE -quota $VOLUME_QUOTA -nomount"
confirm "$C"
{
	date
	diskutil apfs addVolume "$C" APFS "$VOLUME_NAME" -reserve "$VOLUME_RESERVE" -quota "$VOLUME_QUOTA" -nomount
	echo "rc=$?"
} 2>&1 | tee "$LOG"
# The author's run printed a verify error -69845 from diskutil, yet returned
# rc=0 and the volume was fine.
diskutil apfs list "$C" | tee "$WORK/apfs-after.txt"
echo
echo "Next: note the new volume's identifier (e.g. ${C}s9) from the listing and run"
echo "  ./20-make-image.sh <volume identifier>"
