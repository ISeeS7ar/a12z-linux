#!/bin/bash
# hold-sio.sh - alternative HOLDCMD (the author's earlier RUN495 variant): SIO
# firmware only, no GPU firmware (the GPU then stays off). Same rules as
# hold-gfx-sio.sh: ticket once, send, "firmware"; the caller sends the kernelcache.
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
# img4 IM4P OUT: build OUT only if the inputs (path, size, mtime) differ from its stamp
img4() {
	local key
	key="$1 $(wc -c < "$1") $(date -r "$1" +%s) $(wc -c < "$TK") $(date -r "$TK" +%s)"
	if [ -s "$2" ] && [ "$(cat "$2.src" 2>/dev/null)" = "$key" ]; then echo "$2: unchanged"; return 0; fi
	"$IPSW" img4 create --im4p "$1" --im4m "$TK" --output "$2" || return 1
	echo "$key" > "$2.src"
}
img4 "$S" "$PERSONAL_DIR/sio-j417.img4" || exit 1
rc=0; "$IRECOVERY" -f "$PERSONAL_DIR/sio-j417.img4" || rc=$?; echo "send rc=$rc"
rc=0; "$IRECOVERY" -c firmware || rc=$?; echo "firmware rc=$rc"
