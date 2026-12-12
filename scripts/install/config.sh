# config.sh: sizes and paths for the storage scripts, sourced by them.
# Override any value from the environment. Defaults are the author's values.
#
# The author's device: iPad Pro 11" 2nd gen, 128 GB, iPadOS using 39.1 GB.
# Pick sizes that leave iPadOS enough room: the reserve is taken away from the
# shared APFS container immediately and for good.

VOLUME_NAME=${VOLUME_NAME:-Linux}            # new unencrypted APFS volume
VOLUME_RESERVE=${VOLUME_RESERVE:-75g}        # diskutil -reserve (author: 75g = 75,000,000,000 B)
VOLUME_QUOTA=${VOLUME_QUOTA:-75g}            # diskutil -quota   (author: 75g)
IMG_NAME=${IMG_NAME:-a12z-root.img}          # the file Linux lives in
# Image size in bytes, a multiple of 4096. A full-quota allocation fails with
# ENOSPC (APFS metadata needs some of the quota); the author got 72,999,997,440
# out of a 75e9 quota. If allocation fails, delete the partial file and retry
# with a smaller value.
IMG_BYTES=${IMG_BYTES:-72999997440}

# Working directory for logs and the extent lists. These files are
# DEVICE-BOUND (physical NAND offsets of your iPad): never publish or commit.
WORK=${WORK:-$HOME/a12z-install}
# Where build-host-tools.sh puts mkextentfile and da_block_mount
BIN=${BIN:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/bin}
PYTHON=${PYTHON:-python3}

MNT=/Volumes/$VOLUME_NAME
IMG=$MNT/$IMG_NAME

die() { echo "ERROR: $*" >&2; exit 1; }
need_macos() { [ "$(uname -s)" = Darwin ] || die "run this on macOS"; }
need_blocker() {
	pgrep -x da_block_mount >/dev/null ||
		die "da_block_mount is not running (start: ALLOW_VOLNAME=$VOLUME_NAME $BIN/da_block_mount)"
}
confirm() {
	# confirm <word>: the user has to type <word>
	local a
	printf 'Type %s to continue, anything else aborts: ' "$1"
	read -r a
	[ "$a" = "$1" ] || die "aborted"
}
