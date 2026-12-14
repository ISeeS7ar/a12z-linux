#!/bin/bash
# runboot.sh - OPTIONAL AutoDFU rig only (docs/appendix-autodfu-rig.md).
# Cleaned copy of the author's runboot2.sh: up to 4 tries of
# AutoDFU + exploit + iBSS + devicetree/trustcache, then HOLDCMD, the kernelcache
# and bootx (the kernelcache goes last: a firmware upload overwrites iBoot's load buffer).
#
#   BOOTDIR=<bootset-name> scripts/boot/autodfu/runboot.sh <RUNname> <logdir>
#
# Each try runs a12z-autodfu's tools/run448_linux_boot.py in the background:
#   BOOTSEL -> picotool load wrapper UF2 -> "safe" -> wait for a sink on CC ->
#   "dfutry mon=0" (PD contract + Apple DFU VDM) -> "usbdetect" must report DFU
#   (retries for 240 s) -> BOOTSEL -> picotool load passthrough UF2 (exploit) ->
#   wait 120 s for PWND -> iBSS by DFU -> recovery -> devicetree, firmware
#   (trustcache) -> with --hold-before-krnl logs "bootx_hold" and sleeps until
#   23:59:59 (only to park it before the kernelcache).
# The console log is polled every second (max 500 polls) for bootx_hold,
# status_device, Traceback or "] error ". On bootx_hold the runner is killed, so
# its finally block (which would flash the wrapper back) does not run and the
# passthrough stays on the board; then HOLDCMD, the kernelcache and "irecovery -c bootx".
# Any other marker: kill, report, wait 3 s, next try (again starting with AutoDFU).
#
# Recovery rule: after a failed exploit just run AutoDFU again; a fresh
# VDM AutoDFU from the hung DFU gives a usable new DFU, no force restart needed.
# Known race: the runner is killed as soon as status_device appears, possibly
# while its own finally block re-flashes the wrapper; the next try copes via
# BOOTSEL-any, but the end state of a killed try is not deterministic.
set -eu
. "$(dirname "$0")/../common.sh"
: "${AUTODFU_DIR:?set AUTODFU_DIR in config.env}"
: "${WRAPPER_UF2:?set WRAPPER_UF2 in config.env}"
: "${PT_UF2:?set PT_UF2 in config.env}"
R=${1:?usage: BOOTDIR=<set> $0 <RUNname> <logdir>}
C=${2:?usage: BOOTDIR=<set> $0 <RUNname> <logdir>}
BOOTDIR=${BOOTDIR:-boot-ibss18-linux-diag}
export BOOTDIR
check_bootset "$BOOTDIR"
mkdir -p "$C"

for t in 1 2 3 4; do
	F=$C/$R-try$t.console.log
	"$PYTHON" "$AUTODFU_DIR/tools/run448_linux_boot.py" --run "$R" --autodfu \
		--bootx-at 23:59:59 --hold-before-krnl --pwned-timeout 120 --watch-seconds 200 \
		--pt-uf2 "$PT_UF2" --wrapper-uf2 "$WRAPPER_UF2" \
		--boot-dir "$IMAGES_DIR/$BOOTDIR" --output "$C/$R-try$t.jsonl" > "$F" 2>&1 &
	pid=$!
	for i in $(seq 500); do grep -qE "bootx_hold|status_device|Traceback|\] error " "$F" && break; sleep 1; done
	if grep -q bootx_hold "$F"; then
		kill $pid 2>/dev/null || true; sleep 1; date +%T
		if [ -n "${HOLDCMD:-}" ]; then
			echo "HOLDCMD start"
			rc=0; bash -c "$HOLDCMD" || rc=$?
			echo "HOLDCMD rc=$rc"
		fi
		rc=0; "$IRECOVERY" -f "$IMAGES_DIR/$BOOTDIR/kernelcache.img4" > /dev/null || rc=$?
		echo "kernelcache rc=$rc"
		[ $rc = 0 ] || exit 1
		rc=0; "$IRECOVERY" -c bootx || rc=$?
		echo "BOOTX try$t rc=$rc"
		exit 0
	fi
	kill $pid 2>/dev/null || true
	echo "try$t failed: $(grep -oE "status_device|Traceback|\] error .*" "$F" | head -1)"
	sleep 3
done
exit 1
