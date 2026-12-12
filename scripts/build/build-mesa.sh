#!/usr/bin/env bash
# build-mesa.sh: build Mesa (asahi Gallium + Vulkan with the G11/A12Z patches)
# for Debian 13 arm64 in the a12z-mesa-builder container, prefix /opt/mesa-g11.
#
#   source: Mesa 24a0a3bddf5588d7f087e8f40658ba5e17af6094 in the Docker volume
#           a12z-mesa (mounted at /src), patched with mesa/patches/mesa-*.patch
#   output: out/mesa/mesa-g11.tar.gz (contains opt/mesa-g11)
#
# Re-running is incremental (meson/ninja in /src/mesa/build). If the patch
# stack changed since the tree was patched, the script stops; remove the
# volume (make -C scripts/build mesa-clean) and build again.
set -euo pipefail
. "$(dirname "$0")/env.sh"

if ! in_container; then
	exec "$DOCKER" run --rm --platform "$PLATFORM" -e A12Z_IN_CONTAINER=1 \
		-v "$MESA_VOLUME":/src -v "$REPO":/work "$MESA_IMAGE" /work/scripts/build/build-mesa.sh
fi

S=/src/mesa; P=/opt/mesa-g11
if [ ! -d $S/.git ]; then
	git init -q $S
	git -C $S fetch -q --depth 1 "$MESA_URL" "$MESA_REV"
	git -C $S checkout -q FETCH_HEAD
fi
[ "$(git -C $S rev-parse HEAD)" = "$MESA_REV" ] || die "$S is not at $MESA_REV"
cd $S

# Patches in order; .a12z-applied lists name and hash of what is already in the tree
touch .a12z-applied
for p in "$REPO"/mesa/patches/mesa-*.patch; do
	[ -f "$p" ] || die "no patches in mesa/patches"
	n=$(basename "$p")
	h=$(sha256sum "$p" | cut -d' ' -f1)
	if grep -qx "$n $h" .a12z-applied; then echo "already $n"
	elif grep -q "^$n " .a12z-applied; then die "$n changed since it was applied: remove the $MESA_VOLUME volume and build again"
	elif git apply --check "$p"; then git apply "$p"; echo "$n $h" >> .a12z-applied; echo "applied $n"
	else die "patch does not apply: $n"; fi
done

[ -d build ] || meson setup build . --prefix=$P --libdir=lib \
	-Dgallium-drivers=asahi,llvmpipe -Dvulkan-drivers=asahi \
	-Dplatforms=x11,wayland -Dglx=dri -Degl=enabled -Dgbm=enabled \
	-Dgles1=enabled -Dgles2=enabled -Dopengl=true -Dglvnd=enabled \
	-Dllvm=enabled -Dshared-llvm=enabled -Dvideo-codecs= -Dgallium-va=disabled \
	-Dgallium-rusticl=false -Dtools=asahi -Dbuildtype=release
ninja -C build

O=$OUT_DIR/mesa
rm -rf "$O" && mkdir -p "$O"
DESTDIR="$O/root" meson install -C build --no-rebuild --quiet --strip
tar -C "$O/root" -czf "$O/mesa-g11.tar.gz" opt
(cd "$O/root" && find opt -type f -name '*.so*' -print0 | sort -z | xargs -0 sha256sum) > "$O/LIBS.sha256"
rm -rf "$O/root"
cp .a12z-applied "$O/patches-applied.txt"
ls -la "$O/mesa-g11.tar.gz"
log "mesa done"
