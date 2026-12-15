# Sourced by the boot scripts (scripts/boot/*.sh and scripts/boot/autodfu/*.sh):
# load config.env and fill in defaults. Not executable on its own.
BOOT_SCRIPTS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
A12Z_CONFIG=${A12Z_CONFIG:-$BOOT_SCRIPTS/config.env}

# HOLDCMD from the caller's environment wins over config.env (in the author's
# flow HOLDCMD was only ever set in the environment)
_hold_from_env=${HOLDCMD+x}
_hold_value=${HOLDCMD-}
if [ -f "$A12Z_CONFIG" ]; then
	# shellcheck disable=SC1090
	. "$A12Z_CONFIG"
else
	echo "no config: copy $BOOT_SCRIPTS/config.env.example to $A12Z_CONFIG and edit it" >&2
	exit 2
fi
if [ -n "$_hold_from_env" ]; then HOLDCMD=$_hold_value; fi
# no hold step by default: the kernel loads the GPU and SIO firmware itself;
# HOLDCMD=$BOOT_SCRIPTS/hold-gfx-sio.sh has iBoot load them (needs the ticket)
HOLDCMD=${HOLDCMD-}

: "${IMAGES_DIR:?set IMAGES_DIR in config.env}"
FW_DIR=${FW_DIR:-}
PYTHON=${PYTHON:-python3.11}
IRECOVERY=${IRECOVERY:-irecovery}
IPSW=${IPSW:-ipsw}
SSH_TARGET=${SSH_TARGET:-a12z}
ACM_PORT=${ACM_PORT:-/dev/cu.usbmodema12z_dwc21}
ACM_GLOB=${ACM_GLOB:-/dev/cu.usbmodema12z_dwc2*}
APTICKET=${APTICKET:-$IMAGES_DIR/apticket-j417.im4m}
export A12Z_CONFIG HOLDCMD IMAGES_DIR FW_DIR PYTHON IRECOVERY IPSW SSH_TARGET \
	ACM_PORT ACM_GLOB APTICKET
# the author's scripts put Homebrew first; keep that so irecovery/ipsw resolve
export PATH=/opt/homebrew/bin:/usr/local/bin:$PATH

ts() { echo "[$(date +%T)] $*"; }

# check_bootset <name>: the set is given by NAME below IMAGES_DIR, never a path
check_bootset() {
	case "$1" in */*) echo "pass the boot set name only, not a path: $1"; exit 1 ;; esac
	[ -d "$IMAGES_DIR/$1" ] || { echo "no boot set $IMAGES_DIR/$1 (pass the name only)"; exit 1; }
}
