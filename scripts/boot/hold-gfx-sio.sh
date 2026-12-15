#!/bin/bash
# hold-gfx-sio.sh - optional HOLDCMD (the author booted with it until 2026-12-14;
# now the kernel loads GPU and SIO firmware itself). Runs while the iPad sits in
# iBSS recovery (05ac:1281), right before the kernelcache upload and bootx:
#   1. once per device: fetch the personal APTicket (scripts/make-ticket.sh fetch)
#   2. GPU firmware (20G81 armfw_g11g.im4p) + ticket -> IMG4, send, "firmware"
#   3. SIO firmware (24B156 SmartIOFirmware_ASCv2.im4p) + ticket -> IMG4, send, "firmware"
# The caller (boot.sh / runboot.sh) sends the kernelcache afterwards: a firmware
# upload overwrites iBoot's load buffer. The IMG4 files are rebuilt only when the
# im4p or the ticket changed.
# Needs BOOTDIR=<boot set name> in the environment (boot.sh / runboot.sh set it).
# Cleaned from the author's tools/a12z-mini/hold-gfx-sio.sh; same order and the
# same "report rc and carry on" behaviour for the irecovery calls.
set -eu
. "$(dirname "$0")/common.sh"
: "${BOOTDIR:?BOOTDIR (boot set name) must be set}"
: "${FW_DIR:?set FW_DIR in config.env}"
REPO=$(cd "$BOOT_SCRIPTS/../.." && pwd)
PERSONAL_DIR=${PERSONAL_DIR:-$(dirname "$APTICKET")}
mkdir -p "$PERSONAL_DIR"

# GPU firmware first (badapple order: gfx, then sio), same ticket. RUN501: the
# agx driver writes the init block of 16.6.1 (20G81); 18.x and 27.x crash on it.
G=${GFXFW:-$FW_DIR/20G81__iPad8,9/Firmware/agx/armfw_g11g.im4p}
S=$FW_DIR/24B156__iPad8,9/Firmware/SmartIOFirmware_ASCv2.im4p
TK=$APTICKET
if [ ! -s "$TK" ]; then
	# first boot of this device: ask Apple's TSS for the ticket (sends the
	# device identifiers to Apple; needs Apple to still sign 24B156)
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
img4 "$G" "$PERSONAL_DIR/gfx-j417.img4" || exit 1
rc=0; "$IRECOVERY" -f "$PERSONAL_DIR/gfx-j417.img4" || rc=$?; echo "gfx send rc=$rc"
rc=0; "$IRECOVERY" -c firmware || rc=$?; echo "gfx firmware rc=$rc"
sleep 1
img4 "$S" "$PERSONAL_DIR/sio-j417.img4" || exit 1
rc=0; "$IRECOVERY" -f "$PERSONAL_DIR/sio-j417.img4" || rc=$?; echo "send rc=$rc"
rc=0; "$IRECOVERY" -c firmware || rc=$?; echo "firmware rc=$rc"
