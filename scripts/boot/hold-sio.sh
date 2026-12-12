#!/bin/bash
# hold-sio.sh - alternative HOLDCMD (the author's earlier RUN495 variant): SIO
# firmware only, no GPU firmware (the GPU then stays off). Same rules as
# hold-gfx-sio.sh: ticket once, send, "firmware", then re-send the kernelcache.
# Needs BOOTDIR=<boot set name> in the environment.
set -eu
. "$(dirname "$0")/common.sh"
: "${BOOTDIR:?BOOTDIR (boot set name) must be set}"
: "${FW_DIR:?set FW_DIR in config.env}"
REPO=$(cd "$BOOT_SCRIPTS/../.." && pwd)
PERSONAL_DIR=${PERSONAL_DIR:-$(dirname "$APTICKET")}
mkdir -p "$PERSONAL_DIR"

S=$FW_DIR/24B156__iPad8,9/Firmware/SmartIOFirmware_ASCv2.im4p
TK=$APTICKET
if [ ! -s "$TK" ]; then
	"$REPO/scripts/make-ticket.sh" fetch || exit 1
fi
"$IPSW" img4 create --im4p "$S" --im4m "$TK" --output "$PERSONAL_DIR/sio-j417.img4" || exit 1
ls -la "$PERSONAL_DIR/sio-j417.img4"
rc=0; "$IRECOVERY" -f "$PERSONAL_DIR/sio-j417.img4" || rc=$?; echo "send rc=$rc"
rc=0; "$IRECOVERY" -c firmware || rc=$?; echo "firmware rc=$rc"
# the firmware upload replaced the kernelcache in iBoot's load buffer: send it again before bootx
rc=0; "$IRECOVERY" -f "$IMAGES_DIR/$BOOTDIR/kernelcache.img4" > /dev/null || rc=$?
echo "kernelcache re-upload rc=$rc"
