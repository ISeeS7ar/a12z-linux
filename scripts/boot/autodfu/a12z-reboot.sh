#!/bin/bash
# a12z-reboot.sh - OPTIONAL AutoDFU rig only (docs/appendix-autodfu-rig.md).
# Cleaned copy of the author's tools/a12z-reboot.sh: reboot the iPad out of a
# running Linux and boot a boot set again, without touching the iPad.
#
#   [HOLDCMD=...] scripts/boot/autodfu/a12z-reboot.sh <RUNname> <logdir> <bootset-name> [check-command]
#
# Steps, each with a timestamp:
#   1. arm the iPad's watchdog (alarm = COUNT + 0x100000 ticks at 24 MHz, ~44 ms):
#      over ssh if Linux answers, else over the USB ACM console (the initramfs
#      has no python there, devmem does it), else go straight to AutoDFU.
#      A crashed Linux with panic=0 stays hung; only a live Linux can be left
#      this way.
#   2. wait up to 60 s for the passthrough status device 2e8a:4747 (appears when
#      the iPad is gone); carries on after 60 s either way
#   3. runboot.sh (AutoDFU + exploit + bootx, up to 4 tries)
#   4. poll every 2 s, up to 90 times, until ssh answers (prints check-command
#      output, default uptime) or the ACM console shows the initramfs.
# Last line: "A12Z_UP ssh" (exit 0), "A12Z_UP initramfs" (exit 3) or
# "A12Z_DOWN" (exit 1).
# Note: after a successful run the passthrough deliberately stays on the board
# and keeps VBUS on (it is not the "safe" end state of the wrapper).
set -eu
. "$(dirname "$0")/../common.sh"
HERE=$(cd "$(dirname "$0")" && pwd)
R=${1:?usage: $0 <RUNname> <logdir> <bootset-name> [check-command]}
C=${2:?usage: $0 <RUNname> <logdir> <bootset-name> [check-command]}
SET=${3:?usage: $0 <RUNname> <logdir> <bootset-name> [check-command]}
CHECK=${4:-uptime}
PY=$PYTHON
WDT_SH='devmem 0x23d2b001c 32 0; n=$(devmem 0x23d2b0010 32); devmem 0x23d2b0014 32 $(( (n + 0x100000) & 0xffffffff )); devmem 0x23d2b001c 32 4; echo armed'
WDT_PY=$(sed 's/^sync; //' "$HERE/wdtcmd.txt")

if ssh -o ConnectTimeout=4 -o BatchMode=yes "$SSH_TARGET" "sync; $WDT_PY" 2>/dev/null | grep -q armed; then
	ts "watchdog armed over ssh"
elif [ -e "$ACM_PORT" ]; then
	"$PY" "$BOOT_SCRIPTS/acmslow.py" "sync; if which python3 >/dev/null; then $WDT_PY; else $WDT_SH; fi" 6 | grep -q armed \
		&& ts "watchdog armed over ACM" || ts "watchdog not armed (ACM gave no answer), trying AutoDFU anyway"
else
	ts "no ssh and no ACM: iPad not in Linux, going straight to AutoDFU"
fi
for i in $(seq 60); do
	"$PY" -c "import usb.core,sys; sys.exit(0 if usb.core.find(idVendor=0x2e8a,idProduct=0x4747) else 1)" && break; sleep 1
done
ts "RP2350 present, starting boot chain"
mkdir -p "$C"
rc=0
BOOTDIR=$SET "$HERE/runboot.sh" "$R" "$C" > "$C/$R-runboot.log" 2>&1 || rc=$?
ts "boot chain rc=$rc: $(tail -1 "$C/$R-runboot.log")"
[ $rc = 0 ] || { echo A12Z_DOWN; exit 1; }
for i in $(seq 90); do
	if out=$(ssh -o ConnectTimeout=2 -o BatchMode=yes "$SSH_TARGET" "$CHECK" 2>/dev/null); then
		ts "ssh up"; echo "$out"; echo "A12Z_UP ssh"; exit 0
	fi
	# after 60 s without ssh look at the console: an initramfs shell means no root switch
	if [ "$i" -ge 30 ] && [ $((i % 10)) = 0 ] && [ -e "$ACM_PORT" ]; then
		if "$PY" "$BOOT_SCRIPTS/acmslow.py" "ls /newroot >/dev/null 2>&1; [ -x /bin/a12z-dmlinear ] && echo INITRAMFS" 4 | grep -q '^INITRAMFS'; then
			ts "console is the initramfs (no root switch)"; echo "A12Z_UP initramfs"; exit 3
		fi
	fi
	sleep 2
done
echo A12Z_DOWN; exit 1
