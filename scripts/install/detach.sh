#!/bin/bash
# detach.sh [disk] (macOS): unmount the "Linux" volume and eject the iPad's disk.
# [disk] is the iPad's disk as macOS sees it (the external physical disk or the
# synthesized container, e.g. disk14); without it only the volume is unmounted.
# Then detach the LUN on the iPad (docs/05-storage.md) and stop da_block_mount.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.sh
need_macos
sync
if mount | grep -q " on $MNT "; then
	# "force": the normal unmount is refused by loginwindow while the Mac is locked
	diskutil unmount force "$MNT"
fi
if [ $# = 1 ]; then
	sleep 2
	diskutil eject "$1"
fi
echo
echo "On the iPad's ACM console now:"
echo '  L=/sys/kernel/config/usb_gadget/dwc2/functions/mass_storage.dwc2/lun.0'
echo '  sync; echo > $L/file; echo 1 > $L/ro; cat $L/ro $L/file'
