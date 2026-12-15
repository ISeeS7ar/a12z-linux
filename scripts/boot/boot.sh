#!/bin/bash
# boot.sh - boot a boot set on the iPad through a plain RP2350 board running the
# usbliter8-t8027 passthrough firmware (manual-DFU flow, docs/07-booting.md).
#
#   scripts/boot/boot.sh <bootset-name> [check-command]
#
# Before you run it: the iPad is in DFU (entered by hand) and plugged into the
# board's USB-A port, and the board (passthrough firmware) is plugged into this
# computer. The board runs the exploit on its own; this script then:
#   1. waits up to 120 s for 05ac:1227 "PWND:[usbliter8]" (or 2e8a:4747 = failed)
#   2. uploads iBSS.patched.raw by DFU and starts it, waits up to 45 s for
#      iBSS recovery (05ac:1281)
#   3. irecovery: devicetree.img4 + "devicetree", trustcache.img4 + "firmware"
#   4. runs HOLDCMD if set (default none: the kernel loads GPU and SIO firmware;
#      hold-gfx-sio.sh has iBoot load them, needs the ticket)
#   5. kernelcache.img4 (upload), irecovery -c bootx. The kernelcache goes last:
#      a firmware upload overwrites iBoot's load buffer.
#   6. polls ssh (SSH_TARGET) every 2 s up to 90 times and prints check-command's
#      output (default "uptime"); exits 0 "A12Z_UP ssh", 3 "A12Z_UP initramfs",
#      1 "A12Z_DOWN" (also for other failures), 4 exploit failed
#
# Steps 2-5 follow the author's runner (run448_linux_boot.py + runboot2.sh):
# same files, order, timeouts for mode changes and mode checks after every
# command. What differs: no RP2350 flashing, no AutoDFU, no automatic retry, and
# irecovery uploads have no 600 s watchdog here. This exact script has not been
# run by the author (see STATUS-boot.md).
#
# Exploit failed (exit 4, "EXPLOIT-FAILED")? Do NOT send anything to the iPad. Force
# restart it, put it into DFU by hand again, power-cycle the board and rerun
# (docs/troubleshooting.md).
set -eu
. "$(dirname "$0")/common.sh"
SET=${1:?usage: $0 <bootset-name> [check-command]}
CHECK=${2:-uptime}
check_bootset "$SET"
BD=$IMAGES_DIR/$SET
for f in iBSS.patched.raw devicetree.img4 trustcache.img4 kernelcache.img4; do
	[ -f "$BD/$f" ] || { echo "boot set $SET lacks $f"; exit 1; }
done
export BOOTDIR=$SET
[ -f "$BD/BOOTARGS.txt" ] && ts "bootargs: $(cat "$BD/BOOTARGS.txt")"

mode() { "$IRECOVERY" -q 2>/dev/null | sed -n 's/^MODE: *//p' | head -1 || true; }
wait_mode() { # want seconds
	i=0
	while [ $i -lt "$2" ]; do
		[ "$(mode)" = "$1" ] && return 0
		sleep 1; i=$((i + 1))
	done
	return 1
}
send() { # file
	rc=0; "$IRECOVERY" -f "$1" || rc=$?
	ts "send $(basename "$1") rc=$rc"
	[ $rc = 0 ] || { echo "UPLOAD-FAILED-$(basename "$1")"; exit 1; }
}
cmd() { # command; checks that iBoot is still in Recovery afterwards
	rc=0; "$IRECOVERY" -c "$1" || rc=$?
	ts "cmd $1 rc=$rc"
	sleep 1
	m=$(mode)
	ts "mode after $1: ${m:-<none>}"
	[ -n "$m" ] || { echo "FELL-OFF-AFTER-$1"; exit 1; }
}

# 1 + 2: pwned DFU -> iBSS
ts "waiting for the board: iPad in DFU on the USB-A port, board on this computer"
rc=0; "$PYTHON" "$BOOT_SCRIPTS/send-ibss.py" "$BD/iBSS.patched.raw" --pwned-timeout 120 || rc=$?
case $rc in
	0) ;;
	3) echo "EXPLOIT-FAILED: force restart the iPad, enter DFU again, power-cycle the board"; exit 4 ;;
	2) echo "NO-PWNED-DFU"; exit 1 ;;
	*) echo "IBSS-UPLOAD-FAILED rc=$rc"; exit 1 ;;
esac
wait_mode Recovery 45 || { echo "IBSS-NO-RECOVERY (mode: $(mode))"; exit 1; }
# print the recovery info without device-bound lines
"$IRECOVERY" -q 2>/dev/null | grep -v -E '^(ECID|SRNM|IMEI|NONC|SNON)' || true

# optional second stage (not in the current boot sets)
if [ -f "$BD/iBEC.img4" ]; then
	send "$BD/iBEC.img4"
	rc=0; "$IRECOVERY" -c go || rc=$?; ts "cmd go rc=$rc"
	sleep 5
	wait_mode Recovery 60 || { echo "IBEC-NO-RECOVERY"; exit 1; }
fi

# 3: devicetree, empty trustcache, (ramdisk)
send "$BD/devicetree.img4"; cmd devicetree
send "$BD/trustcache.img4"; cmd firmware
if [ -f "$BD/ramdisk.img4" ]; then send "$BD/ramdisk.img4"; cmd ramdisk; fi
ts "bootx_hold"

# 4: hold step
if [ -n "${HOLDCMD:-}" ]; then
	echo "HOLDCMD start"
	rc=0; bash -c "$HOLDCMD" || rc=$?
	echo "HOLDCMD rc=$rc"
fi

# 5: kernelcache (after the firmware, which would overwrite it), bootx
send "$BD/kernelcache.img4"
rc=0; "$IRECOVERY" -c bootx || rc=$?
echo "BOOTX rc=$rc"

# 6: wait for Linux (same polling as the author's reboot script)
for i in $(seq 90); do
	if out=$(ssh -o ConnectTimeout=2 -o BatchMode=yes "$SSH_TARGET" "$CHECK" 2>/dev/null); then
		ts "ssh up"; echo "$out"; echo "A12Z_UP ssh"; exit 0
	fi
	# after 60 s without ssh look at the console: an initramfs shell means no root switch
	if [ "$i" -ge 30 ] && [ $((i % 10)) = 0 ] && [ -e "$ACM_PORT" ]; then
		if "$PYTHON" "$BOOT_SCRIPTS/acmslow.py" "ls /newroot >/dev/null 2>&1; [ -x /bin/a12z-dmlinear ] && echo INITRAMFS" 4 | grep -q '^INITRAMFS'; then
			ts "console is the initramfs (no root switch)"; echo "A12Z_UP initramfs"; exit 3
		fi
	fi
	sleep 2
done
echo A12Z_DOWN; exit 1
