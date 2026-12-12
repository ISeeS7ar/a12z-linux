# shellcheck shell=bash
# Shared settings for the scripts in scripts/build/. Sourced, not executed.
#
# Every build script runs on the host and re-executes itself inside the
# matching container. Inside the container the repository is mounted at /work,
# so all paths below are derived from the script location and are valid on
# both sides.

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
BUILD_DIR=$REPO/build           # cloned dependencies (deps.sh)
OUT_DIR=$REPO/out               # everything the build produces

DOCKER=${DOCKER:-docker}
# The images must be arm64: the static busybox and a12z-dmlinear in the
# initramfs are taken from / built in the container. On an arm64 host this is
# native; on x86_64 it needs binfmt/qemu emulation.
PLATFORM=${PLATFORM:-linux/arm64}
BUILDER_IMAGE=${BUILDER_IMAGE:-a12z-builder}
MESA_IMAGE=${MESA_IMAGE:-a12z-mesa-builder}
# The kernel tree lives in a Docker volume because it needs a case-sensitive
# file system (a bind mount from macOS is case-insensitive).
KSRC_VOLUME=${KSRC_VOLUME:-a12z-src}
MESA_VOLUME=${MESA_VOLUME:-a12z-mesa}

# Pinned dependencies. The kernel and m1n1 commits are read from linux/BASE
# and m1n1/BASE so that there is one source of truth.
BADAPPLE_URL=https://github.com/kieroid/badapple.git
BADAPPLE_REV=06092a2b7647ddc26b79308a1cebd0ff778fa3da
HOOLOCK_DOCS_URL=https://github.com/HoolockLinux/docs.git
HOOLOCK_DOCS_REV=23ebe1fbc375599221553a7e1815e5de182a6b42
APFS_URL=https://github.com/linux-apfs/linux-apfs-rw.git
APFS_REV=e9bd164b346c1cfae8bf4cb199ee41eef3438e30
MESA_URL=https://gitlab.freedesktop.org/mesa/mesa.git
MESA_REV=24a0a3bddf5588d7f087e8f40658ba5e17af6094

die() { echo "error: $*" >&2; exit 1; }
log() { echo "== $*"; }
in_container() { [ "${A12Z_IN_CONTAINER:-}" = 1 ]; }

# base_field <file> <key>: value of "key:" in linux/BASE or m1n1/BASE
base_field() {
	awk -v k="$2:" '$1 == k { print $2; exit }' "$1"
}

sha256() {
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"
	else shasum -a 256 "$@"; fi
}

# patch_stamp <dir>: one hash over the names and contents of a patch stack,
# used to notice that a tree was patched with a different stack
patch_stamp() {
	(cd "$1" && sha256 ./*.patch) | sha256 | cut -d' ' -f1
}

# fetch_pinned <dir> <url> <full commit>: shallow checkout of exactly one
# commit. Refuses an existing checkout that is at a different commit.
fetch_pinned() {
	local dir=$1 url=$2 rev=$3
	if [ -d "$dir/.git" ]; then
		local have
		have=$(git -C "$dir" rev-parse HEAD)
		[ "$have" = "$rev" ] || die "$dir is at $have, expected $rev; remove it and run again"
		return 0
	fi
	git init -q "$dir"
	git -C "$dir" remote add origin "$url"
	git -C "$dir" fetch -q --depth 1 origin "$rev"
	git -C "$dir" checkout -q FETCH_HEAD
	[ "$(git -C "$dir" rev-parse HEAD)" = "$rev" ] || die "$dir: fetched commit is not $rev"
}

# apply_stack <tree> <patch dir> <glob prefix>: apply every patch in name
# order to a git tree. Resets the tree first if it was patched with a
# different stack. Aborts on the first patch that does not apply.
apply_stack() {
	local tree=$1 pdir=$2 prefix=$3 stamp have=""
	stamp=$(patch_stamp "$pdir")
	[ -f "$tree/.a12z-patches" ] && have=$(cat "$tree/.a12z-patches")
	if [ "$have" = "$stamp" ]; then
		log "$tree: patch stack already applied ($stamp)"
		return 0
	fi
	if [ -n "$have" ] || [ -n "$(git -C "$tree" status --porcelain --untracked-files=no)" ]; then
		log "$tree: resetting to the base commit before applying the patch stack"
		git -C "$tree" reset -q --hard HEAD
		git -C "$tree" clean -fdq
	fi
	local p n=0
	for p in "$pdir/$prefix"-*.patch; do
		[ -f "$p" ] || die "no patches matching $pdir/$prefix-*.patch"
		git -C "$tree" apply "$p" || die "patch does not apply: $(basename "$p") (tree $tree)"
		n=$((n + 1))
	done
	echo "$stamp" > "$tree/.a12z-patches"
	log "$tree: applied $n patches"
}
