#!/bin/bash
# make-ticket.sh - get the per-device APTicket (IM4M) that iBoot needs before it
# loads the GPU and SIO coprocessor firmware. Only for the optional hold step:
# by default the kernel loads that firmware itself and no ticket is needed.
#
#   scripts/make-ticket.sh stub     build the TSS stub directory (no device needed)
#   scripts/make-ticket.sh fetch    ask Apple's TSS server for the ticket; the iPad
#                                   must be sitting in (pwned) iBSS recovery
#   scripts/make-ticket.sh          stub (if missing), then fetch
#
# In the author's flow the fetch runs automatically inside the hold step
# (scripts/boot/hold-gfx-sio.sh) the first time the ticket file is missing,
# because iBSS recovery during a boot is the only moment the iPad is in a state
# idevicerestore can query. See docs/03-firmware.md, "Per-device APTicket".
#
# PRIVACY: "fetch" sends the iPad's identifiers (ECID, nonce, board/chip IDs) to
# Apple's signing server (TSS). The resulting ticket and the .shsh file are
# device-bound: never commit, upload or share them.
#
# It only works while Apple still signs iPadOS 27.2.1 (24B156) for iPad8,9: the
# request is made for the 24B156 BuildManifest. When Apple stops signing that
# build, this step fails and no replacement is documented.
#
# Configuration comes from scripts/boot/config.env (if present) or the environment:
#   FW_DIR, PYTHON, IDEVICERESTORE, TSS_STUB_DIR, APTICKET, TICKET_WORK_DIR
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
CONFIG=${A12Z_CONFIG:-$HERE/boot/config.env}
# shellcheck disable=SC1090
[ -f "$CONFIG" ] && . "$CONFIG"

FW_DIR=${FW_DIR:-./fw}
PYTHON=${PYTHON:-python3.11}
IDEVICERESTORE=${IDEVICERESTORE:-idevicerestore}
TSS_STUB_DIR=${TSS_STUB_DIR:-$FW_DIR/tss-stub}
APTICKET=${APTICKET:-./personal/apticket-j417.im4m}
TICKET_WORK_DIR=${TICKET_WORK_DIR:-$(dirname "$APTICKET")/tss}
SRC=$FW_DIR/24B156__iPad8,9

stub() {
	# Recorded construction: idevicerestore -t insists that every file
	# the manifest names exists, so the stub holds the real 24B156 BuildManifest
	# and Restore.plist plus, for every manifest path, the real file if it was
	# downloaded and is smaller than 50 MB, else an empty placeholder.
	[ -f "$SRC/BuildManifest.plist" ] || { echo "missing $SRC/BuildManifest.plist (run scripts/fetch-firmware.sh)"; exit 1; }
	[ -f "$SRC/Restore.plist" ] || { echo "missing $SRC/Restore.plist (run scripts/fetch-firmware.sh)"; exit 1; }
	rm -rf "$TSS_STUB_DIR"
	mkdir -p "$TSS_STUB_DIR"
	"$PYTHON" - "$SRC" "$TSS_STUB_DIR" <<'EOF'
import plistlib,os,shutil,sys
src,dst=sys.argv[1],sys.argv[2]
m=plistlib.load(open(src+"/BuildManifest.plist","rb"))
shutil.copy(src+"/BuildManifest.plist",dst)
n=0
for b in m["BuildIdentities"]:
    for k,v in b["Manifest"].items():
        p=v.get("Info",{}).get("Path")
        if not p: continue
        d=os.path.join(dst,p); os.makedirs(os.path.dirname(d),exist_ok=True)
        if os.path.exists(d): continue
        s=os.path.join(src,p)
        if os.path.isfile(s) and os.path.getsize(s)<50_000_000: shutil.copy(s,d)
        else: open(d,"wb").close()
        n+=1
print("files",n)
EOF
	cp "$SRC/Restore.plist" "$TSS_STUB_DIR/"
	echo "stub ready: $TSS_STUB_DIR"
}

fetch() {
	# identical to the author's hold script: idevicerestore -t (ticket only, no
	# restore) against the stub, then ApImg4Ticket out of the (gzipped) SHSH plist
	[ -f "$TSS_STUB_DIR/BuildManifest.plist" ] || { echo "no TSS stub in $TSS_STUB_DIR (run: $0 stub)"; exit 1; }
	mkdir -p "$(dirname "$APTICKET")"
	rm -rf "$TICKET_WORK_DIR"; mkdir -p "$TICKET_WORK_DIR"
	rc=0
	"$IDEVICERESTORE" -t -C "$TICKET_WORK_DIR" "$TSS_STUB_DIR" > "$TICKET_WORK_DIR/idevicerestore-t.log" 2>&1 || rc=$?
	echo "idevicerestore rc=$rc"
	f=$(ls "$TICKET_WORK_DIR"/shsh/*.shsh* 2>/dev/null | head -1 || true)
	[ -n "$f" ] || { echo "no shsh (see $TICKET_WORK_DIR/idevicerestore-t.log; it contains device identifiers)"; exit 1; }
	"$PYTHON" -c "import gzip,plistlib,sys
d=open(sys.argv[1],\"rb\").read()
try: d=gzip.decompress(d)
except Exception: pass
open(sys.argv[2],\"wb\").write(plistlib.loads(d)[\"ApImg4Ticket\"])" "$f" "$APTICKET"
	echo "ticket written: $APTICKET (device-bound, keep private)"
}

case "${1:-all}" in
	stub) stub ;;
	fetch) fetch ;;
	all) [ -f "$TSS_STUB_DIR/BuildManifest.plist" ] || stub; fetch ;;
	*) echo "usage: $0 [stub|fetch]"; exit 2 ;;
esac
