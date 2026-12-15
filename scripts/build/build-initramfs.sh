#!/usr/bin/env bash
# build-initramfs.sh: assemble the busybox initramfs in the a12z-builder container.
#
# Contents:
#   /bin/busybox                      static aarch64 busybox of the container (busybox-static)
#   /init                             initramfs/init
#   /lib/firmware/apple/j417-mtfw.bin       touch firmware          } only if present
#   /lib/firmware/apple/t8027-usb3-sram.bin USB3 PHY SRAM table     } in $FW_DIR
#   /lib/firmware/apple/aop-ipad8b.bin      AOP (sensor) firmware   }
#   /lib/firmware/apple/agx-g11g-20G81.bin  GPU firmware            }
#   /lib/firmware/apple/sio-t8027.bin       SIO (audio DMA) firmware}
#   /lib/firmware/brcm/...                  Wi-Fi/Bluetooth firmware}
#   /bin/a12z-dmlinear + /etc/a12z-root.extents   only if $FW_DIR/a12z-root.extents exists
#
# Without a12z-root.extents the initramfs does not switch to the Debian root
# and stays in its diagnostic shell (USB ACM console), which is what the
# install procedure needs before the root image exists.
#
# Variables:
#   FW_DIR   directory filled by scripts/fetch-firmware.sh and the install
#            procedure (default: ./fw in the repository). Host path, mounted
#            read-only. Expected layout:
#              apple/j417-mtfw.bin  apple/t8027-usb3-sram.bin  apple/aop-ipad8b.bin
#              brcm/  a12z-root.extents
#
# Output: out/initramfs/initramfs.gz and out/initramfs/CONTENTS.txt
set -euo pipefail
. "$(dirname "$0")/env.sh"

if ! in_container; then
	FW_DIR=${FW_DIR:-$REPO/fw}
	fwmount=()
	if [ -d "$FW_DIR" ]; then
		fwmount=(-v "$(cd "$FW_DIR" && pwd)":/fw:ro)
	else
		echo "note: $FW_DIR does not exist; building an initramfs without firmware and without root map" >&2
	fi
	exec "$DOCKER" run --rm --platform "$PLATFORM" -e A12Z_IN_CONTAINER=1 \
		-v "$REPO":/work ${fwmount[@]+"${fwmount[@]}"} -w /work "$BUILDER_IMAGE" \
		/work/scripts/build/build-initramfs.sh
fi

FW=/fw
O=$OUT_DIR/initramfs
R=$O/root
rm -rf "$O" && mkdir -p "$R/bin"

[ "$(file -b /bin/busybox | grep -c 'ARM aarch64')" = 1 ] || die "/bin/busybox in the container is not aarch64 (wrong --platform?)"
cp /bin/busybox "$R/bin/busybox"
install -m 755 "$REPO/initramfs/init" "$R/init"

# touch controller firmware; the driver is built in and probes before the root
if [ -f "$FW/apple/j417-mtfw.bin" ]; then
	mkdir -p "$R/lib/firmware/apple"
	install -m 644 "$FW/apple/j417-mtfw.bin" "$R/lib/firmware/apple/j417-mtfw.bin"
else
	echo "note: no apple/j417-mtfw.bin in FW_DIR, touch will not work" >&2
fi
# USB3 PHY SRAM table; without it the port stays at USB 2.0 speeds
if [ -f "$FW/apple/t8027-usb3-sram.bin" ]; then
	mkdir -p "$R/lib/firmware/apple"
	install -m 644 "$FW/apple/t8027-usb3-sram.bin" "$R/lib/firmware/apple/t8027-usb3-sram.bin"
else
	echo "note: no apple/t8027-usb3-sram.bin in FW_DIR, no SuperSpeed" >&2
fi
# AOP firmware; the loader is built in and starts the sensor coprocessor
# before the root is mounted. Without it there are no motion/light sensors
# (or build the DTB with -DA12Z_NO_AOP for the direct drivers).
if [ -f "$FW/apple/aop-ipad8b.bin" ]; then
	mkdir -p "$R/lib/firmware/apple"
	install -m 644 "$FW/apple/aop-ipad8b.bin" "$R/lib/firmware/apple/aop-ipad8b.bin"
else
	echo "note: no apple/aop-ipad8b.bin in FW_DIR, no sensors (see DTS_DEFS=-DA12Z_NO_AOP)" >&2
fi
# GPU and SIO firmware: agx and apple-sio load them themselves when iBoot did
# not (no ticket needed); both drivers are built in and probe before the root
for f in agx-g11g-20G81.bin:"no GPU" sio-t8027.bin:"no audio"; do
	if [ -f "$FW/apple/${f%%:*}" ]; then
		mkdir -p "$R/lib/firmware/apple"
		install -m 644 "$FW/apple/${f%%:*}" "$R/lib/firmware/apple/${f%%:*}"
	else
		echo "note: no apple/${f%%:*} in FW_DIR, ${f#*:} (unless iBoot loads it in a hold step)" >&2
	fi
done
# BCM4378B1 Wi-Fi/Bluetooth firmware (board mulana), renamed for brcmfmac and
# hci_bcm4377; both drivers are built in
if [ -d "$FW/brcm" ]; then
	mkdir -p "$R/lib/firmware/brcm"
	cp -R "$FW/brcm/." "$R/lib/firmware/brcm/"
	chmod -R u=rwX,go=rX "$R/lib/firmware/brcm"
else
	echo "note: no brcm/ in FW_DIR, no Wi-Fi/Bluetooth" >&2
fi
# dm-linear root over the APFS image file, if its extent map exists
if [ -f "$FW/a12z-root.extents" ]; then
	grep -q '^store ' "$FW/a12z-root.extents" || die "a12z-root.extents has no 'store' line (see initramfs/a12z-dmlinear.c)"
	grep -q '^ext4 ' "$FW/a12z-root.extents" || die "a12z-root.extents has no 'ext4' line (see initramfs/a12z-dmlinear.c)"
	grep -q '^ext ' "$FW/a12z-root.extents" || die "a12z-root.extents has no 'ext' lines"
	gcc -static -O2 -o "$O/a12z-dmlinear" "$REPO/initramfs/a12z-dmlinear.c"
	install -m 755 "$O/a12z-dmlinear" "$R/bin/a12z-dmlinear"
	mkdir -p "$R/etc"
	install -m 644 "$FW/a12z-root.extents" "$R/etc/a12z-root.extents"
else
	echo "note: no a12z-root.extents in FW_DIR, the initramfs will stay in its shell" >&2
fi

(cd "$R" && find . | sort | cpio -o -H newc -R 0:0 2>/dev/null) | gzip -9 > "$O/initramfs.gz"
(cd "$R" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "$O/CONTENTS.txt"
rm -rf "$R"
log "initramfs done: $(wc -c < "$O/initramfs.gz") bytes"
cat "$O/CONTENTS.txt"
