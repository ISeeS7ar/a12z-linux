#!/usr/bin/env bash
# apply-patches.sh <linux|m1n1|mesa> <checkout>
#
# Apply one patch stack of this repository to your own checkout, without the
# containers. The checkout must be at the base commit (linux/BASE, m1n1/BASE;
# Mesa 24a0a3bddf5588d7f087e8f40658ba5e17af6094) and clean. Patches are
# applied in name order with git apply; the script stops at the first one that
# does not apply.
set -euo pipefail
. "$(dirname "$0")/env.sh"

[ $# = 2 ] || die "usage: $0 <linux|m1n1|mesa> <checkout>"
tree=$1 dir=$2
case $tree in
linux|m1n1) want=$(base_field "$REPO/$tree/BASE" commit) ;;
mesa) want=$MESA_REV ;;
*) die "unknown tree $tree (linux, m1n1 or mesa)" ;;
esac
[ -d "$dir/.git" ] || die "$dir is not a git checkout"
have=$(git -C "$dir" rev-parse HEAD)
[ "$have" = "$want" ] || die "$dir is at $have, the patches are for $want"
[ -z "$(git -C "$dir" status --porcelain --untracked-files=no)" ] || die "$dir has local changes"

for p in "$REPO/$tree/patches/$tree"-*.patch; do
	[ -f "$p" ] || die "no patches in $tree/patches"
	git -C "$dir" apply "$p" || die "patch does not apply: $(basename "$p")"
	echo "applied $(basename "$p")"
done
