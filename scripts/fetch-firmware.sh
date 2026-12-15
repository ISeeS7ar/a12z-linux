#!/bin/bash
# fetch-firmware.sh - download the Apple files the A12Z (iPad8,9, J417) boot needs
# straight from Apple's CDN with blacktop/ipsw (partial downloads, never a whole
# IPSW), check them against the SHA-256 of the author's copies, and convert them.
#
#   FW_DIR=./fw BADAPPLE_DIR=/path/to/badapple scripts/fetch-firmware.sh
#
# Environment:
#   FW_DIR          output directory (default ./fw). Nothing in it may be
#                   committed or redistributed: it is Apple firmware.
#   IPSW            ipsw binary (default: ipsw from PATH)
#   PYTHON          Python 3.11 (default: python3.11)
#   BADAPPLE_DIR    checkout of https://github.com/kieroid/badapple (06092a2);
#                   needed only to patch the iBSS (tools/iboot-image4-patch.py).
#                   Without it the patch step is skipped and only iBSS.raw is made.
#   WITH_22G100_DT  1 = also fetch the iPadOS 18.6.2 DeviceTree (used by the
#                   author's boot sets up to 550, not by the current set)
#
# Which build each file comes from (see docs/03-firmware.md):
#   22G100 (iPadOS 18.6.2)  iBSS. The 24B156 iBSS never starts m1n1.
#   24B156 (iPadOS 27.2.1)  DeviceTree (current working boot set), SmartIO (SIO)
#                           firmware, AOP (sensor coprocessor) firmware, J417
#                           multitouch firmware, BuildManifest and
#                           Restore.plist (ticket request), kernelcache (only to
#                           extract com.apple.driver.AppleT8027TypeCPhy for the
#                           USB3 PHY table)
#   20G81  (iPadOS 16.6.1)  GPU firmware armfw_g11g.im4p. 18.x/27.x GPU firmware
#                           crashes the agx driver.
#   Wi-Fi/Bluetooth         not on the CDN in a form used here: taken from the
#                           iPad's own iPadOS system volume, see the note at the end.
#
# Outputs in $FW_DIR/out/:
#   iBSS.raw, iBSS.patched.raw (if BADAPPLE_DIR), DeviceTree.j417ap.bin,
#   J417_Multitouch.plist, j417-mtfw.bin, t8027-usb3-sram.bin, aop-ipad8b.bin
# Inputs used directly by the boot scripts stay where ipsw puts them:
#   $FW_DIR/20G81__iPad8,9/Firmware/agx/armfw_g11g.im4p
#   $FW_DIR/24B156__iPad8,9/Firmware/SmartIOFirmware_ASCv2.im4p
#   $FW_DIR/24B156__iPad8,9/BuildManifest.plist (+ Restore.plist) for make-ticket.sh
set -eu

FW_DIR=${FW_DIR:-./fw}
IPSW=${IPSW:-ipsw}
PYTHON=${PYTHON:-python3.11}
BADAPPLE_DIR=${BADAPPLE_DIR:-}
WITH_22G100_DT=${WITH_22G100_DT:-0}
DEVICE=iPad8,9
REPO=$(cd "$(dirname "$0")/.." && pwd)

mkdir -p "$FW_DIR"
FW_DIR=$(cd "$FW_DIR" && pwd)
OUT=$FW_DIR/out
mkdir -p "$OUT"

# SHA-256 of the files as the author downloaded/produced them (2026-12). The
# Apple files are fixed parts of signed IPSWs, so a mismatch means a wrong file.
H_IBSS_22G100_IM4P=76019ee62e87e3d349b45cf291816b0265b9d3ff5061db649e800b6df47214a3
H_IBSS_22G100_RAW=670ce54dd9f0384223342cc17fd4f0d5ae25cc7f406f3ecfcab65bb8941999fc
H_IBSS_22G100_PATCHED=c5929850344b8bee222894572223837dad95201c47343168a8844f515467a1f2
H_DT_22G100_IM4P=e760f973391ae9f24fa8de948439525df1d226b545ddb61fb8ceca411e3e299b
H_DT_24B156_IM4P=5f1a06719f624811849033b5bf31dbdccc272d0412b8553df1e4c9bc8056f5ac
H_DT_24B156_BIN=f406adf9aa94315126c89ffd59fc4859b012dcea98830a29f5bae5ecdf1500d6
H_BUILDMANIFEST_24B156=e0565f9ccb5474b9c349372de6e5295dff388fe330061d8d408a74ab2f7d8a26
H_RESTORE_24B156=84619345c305426e06e573901f64c1509fdf1c6896b654bb97e9fc36c3c7254f
H_SIO_24B156=a3dc2e8674b32a94ae4cf039c0a41cb0cdde3b37bbd97d60c21d96ba8ed4712b
H_MT_24B156_IM4P=bdbfd12e7363c6abeac08d96221a150f1168a3fe7f9d95607361cfb8e15475bc
H_MT_24B156_PLIST=90d414fb7b2c9108a62b65e13beae9195e44ea801c83ec2b8fab5df90c74d4cd
H_MTFW_BIN=7db726af376d028157f785b7f772f1e434f5231fcbd20b9d1d7a3a6d096200e9
H_AOP_24B156_IM4P=553b4dbb0dace0ba8d24267ae018c6715d07f0cf6bc7d6840ab1ed046a814bc6
H_AOP_24B156_BIN=39bcdea4716c4bf00daa78373a27f526b359e4e87a2d34314f28b4fe1d5064f9
H_KC_24B156=dabc3c6c665909e8b0b91b5553fa8c012d89fc9c9a459d6da03b0e6416a7df24
H_GFX_20G81=a52ce5f5131f18dca6b382d0f260f73783528f0ba93856723631c79e90969220
# kernel-loaded Mach-Os (firmware/coproc.py)
H_AGX_BIN=20ff8ed6c25b07c9286ad70e6b6956032b59f880a00d191a04ae8cdd68d337fb
H_SIO_BIN=2ff1db553e644db1166e670c92cc4875be201a794e04e1c5577a247bc5496b28
# The kext and the usb3-sram.bin hashes are checked inside firmware/usb3-sram.py.

log() { echo "== $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

sha256() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | cut -d' ' -f1
	else
		sha256sum "$1" | cut -d' ' -f1
	fi
}

verify() { # file expected-sha256
	[ -f "$1" ] || die "missing $1"
	got=$(sha256 "$1")
	[ "$got" = "$2" ] || die "SHA-256 mismatch for $1: got $got, expected $2"
	echo "   ok  $2  $(basename "$1")"
}

# ipsw writes <build>__<device>/<path inside the IPSW> below the -o directory
fwpath() { # build relative-path
	echo "$FW_DIR/$1__$DEVICE/$2"
}

dl() { # selector-flag selector-value pattern
	log "ipsw download ipsw --device $DEVICE $1 $2 --pattern '$3'"
	"$IPSW" download ipsw --device "$DEVICE" "$1" "$2" --pattern "$3" -y -o "$FW_DIR"
}

need() { # file expected-sha256 selector-flag selector-value pattern
	if [ -f "$1" ] && [ "$(sha256 "$1")" = "$2" ]; then
		echo "   have $(basename "$1")"
	else
		dl "$3" "$4" "$5"
	fi
	verify "$1" "$2"
}

command -v "$IPSW" >/dev/null 2>&1 || die "ipsw not found (brew install blacktop/tap/ipsw)"
command -v "$PYTHON" >/dev/null 2>&1 || die "$PYTHON not found"

# --- iPadOS 18.6.2 (22G100): iBSS ---------------------------------------------
IBSS_IM4P=$(fwpath 22G100 Firmware/dfu/iBSS.j417.RELEASE.im4p)
need "$IBSS_IM4P" $H_IBSS_22G100_IM4P --version 18.6.2 '^Firmware/dfu/iBSS.j417.RELEASE.im4p$'

if [ "$WITH_22G100_DT" = 1 ]; then
	DT18_IM4P=$(fwpath 22G100 Firmware/all_flash/DeviceTree.j417ap.im4p)
	need "$DT18_IM4P" $H_DT_22G100_IM4P --version 18.6.2 '^Firmware/all_flash/DeviceTree.j417ap.im4p$'
fi

# --- iPadOS 27.2.1 (24B156) ---------------------------------------------------
BM=$(fwpath 24B156 BuildManifest.plist)
DT_IM4P=$(fwpath 24B156 Firmware/all_flash/DeviceTree.j417ap.im4p)
if ! { [ -f "$BM" ] && [ -f "$DT_IM4P" ]; }; then
	dl --build 24B156 '^(BuildManifest.plist|Firmware/all_flash/DeviceTree.j417ap.im4p)$'
fi
verify "$BM" $H_BUILDMANIFEST_24B156
verify "$DT_IM4P" $H_DT_24B156_IM4P

RP=$(fwpath 24B156 Restore.plist)
SIO=$(fwpath 24B156 Firmware/SmartIOFirmware_ASCv2.im4p)
if ! { [ -f "$RP" ] && [ -f "$SIO" ]; }; then
	dl --build 24B156 '^(Restore.plist|Firmware/SmartIOFirmware_ASCv2.im4p)$'
fi
verify "$RP" $H_RESTORE_24B156
verify "$SIO" $H_SIO_24B156

MT=$(fwpath 24B156 Firmware/J417_Multitouch.im4p)
need "$MT" $H_MT_24B156_IM4P --build 24B156 'J417_Multitouch'

AOP=$(fwpath 24B156 Firmware/AOP/aopfw-ipad8baop.RELEASE.im4p)
need "$AOP" $H_AOP_24B156_IM4P --build 24B156 '^Firmware/AOP/aopfw-ipad8baop.RELEASE.im4p$'

KC=$(fwpath 24B156 kernelcache.release.ipad8b)
need "$KC" $H_KC_24B156 --build 24B156 '^kernelcache\.release\.ipad8b$'

# --- iPadOS 16.6.1 (20G81): GPU firmware --------------------------------------
GFX=$(fwpath 20G81 Firmware/agx/armfw_g11g.im4p)
need "$GFX" $H_GFX_20G81 --build 20G81 'armfw_g11'

# --- conversions --------------------------------------------------------------
log "iBSS (22G100): im4p -> raw"
[ -f "$OUT/iBSS.raw" ] || "$IPSW" img4 im4p extract -o "$OUT/iBSS.raw" "$IBSS_IM4P"
verify "$OUT/iBSS.raw" $H_IBSS_22G100_RAW
if [ -n "$BADAPPLE_DIR" ]; then
	log "iBSS: neutralise image4_validate_property_callback (badapple iboot-image4-patch.py)"
	[ -f "$OUT/iBSS.patched.raw" ] || \
		"$PYTHON" "$BADAPPLE_DIR/tools/iboot-image4-patch.py" "$OUT/iBSS.raw" "$OUT/iBSS.patched.raw"
	verify "$OUT/iBSS.patched.raw" $H_IBSS_22G100_PATCHED
else
	echo "   BADAPPLE_DIR not set: iBSS.patched.raw not made (see docs/03-firmware.md)"
fi

log "DeviceTree (24B156): im4p -> bin"
[ -f "$OUT/DeviceTree.j417ap.bin" ] || \
	"$IPSW" img4 im4p extract -o "$OUT/DeviceTree.j417ap.bin" "$DT_IM4P"
verify "$OUT/DeviceTree.j417ap.bin" $H_DT_24B156_BIN
if [ "$WITH_22G100_DT" = 1 ]; then
	# no reference hash for the extracted 22G100 payload was recorded
	[ -f "$OUT/DeviceTree.j417ap-22G100.bin" ] || \
		"$IPSW" img4 im4p extract -o "$OUT/DeviceTree.j417ap-22G100.bin" "$DT18_IM4P"
fi

log "touch: J417_Multitouch.im4p -> plist -> j417-mtfw.bin (personality K1F19,7)"
[ -f "$OUT/J417_Multitouch.plist" ] || \
	"$IPSW" img4 im4p extract -o "$OUT/J417_Multitouch.plist" "$MT"
verify "$OUT/J417_Multitouch.plist" $H_MT_24B156_PLIST
"$PYTHON" "$REPO/firmware/mtfw.py" "$OUT/J417_Multitouch.plist" "$OUT/j417-mtfw.bin" K1F19,7
verify "$OUT/j417-mtfw.bin" $H_MTFW_BIN

log "AOP: aopfw-ipad8baop.RELEASE.im4p -> aop-ipad8b.bin (Mach-O, loaded by the kernel)"
[ -f "$OUT/aop-ipad8b.bin" ] || "$IPSW" img4 im4p extract -o "$OUT/aop-ipad8b.bin" "$AOP"
verify "$OUT/aop-ipad8b.bin" $H_AOP_24B156_BIN

log "GPU/SIO: im4p -> Mach-O (loaded by the kernel itself, no ticket)"
[ -f "$OUT/armfw_g11g.raw" ] || "$IPSW" img4 im4p extract -o "$OUT/armfw_g11g.raw" "$GFX"
[ -f "$OUT/SmartIOFirmware_ASCv2.raw" ] || \
	"$IPSW" img4 im4p extract -o "$OUT/SmartIOFirmware_ASCv2.raw" "$SIO"
"$PYTHON" "$REPO/firmware/coproc.py" gpu "$OUT/armfw_g11g.raw" "$OUT/agx-g11g-20G81.bin"
verify "$OUT/agx-g11g-20G81.bin" $H_AGX_BIN
"$PYTHON" "$REPO/firmware/coproc.py" sio "$OUT/SmartIOFirmware_ASCv2.raw" "$OUT/sio-t8027.bin"
verify "$OUT/sio-t8027.bin" $H_SIO_BIN

log "USB3 PHY: kernelcache -> com.apple.driver.AppleT8027TypeCPhy -> t8027-usb3-sram.bin"
KDIR=$FW_DIR/kc-24B156
mkdir -p "$KDIR"
DEC=$(find "$KDIR" -type f -name '*.decompressed' | head -1)
if [ -z "$DEC" ]; then
	"$IPSW" kernel dec "$KC" --output "$KDIR"
	DEC=$(find "$KDIR" -type f -name '*.decompressed' | head -1)
fi
[ -n "$DEC" ] || die "ipsw kernel dec produced no *.decompressed file in $KDIR"
KEXT=$(find "$KDIR" -type f -name com.apple.driver.AppleT8027TypeCPhy | head -1)
if [ -z "$KEXT" ]; then
	"$IPSW" kernel extract "$DEC" com.apple.driver.AppleT8027TypeCPhy --output "$KDIR"
	KEXT=$(find "$KDIR" -type f -name com.apple.driver.AppleT8027TypeCPhy | head -1)
fi
[ -n "$KEXT" ] || die "ipsw kernel extract did not produce com.apple.driver.AppleT8027TypeCPhy"
# usb3-sram.py checks the kext SHA-256 and the result SHA-256 itself
"$PYTHON" "$REPO/firmware/usb3-sram.py" "$KEXT" "$OUT/t8027-usb3-sram.bin"

# layout the build scripts read (docs/fw-dir-layout.md)
mkdir -p "$FW_DIR/apple"
cp "$OUT/j417-mtfw.bin" "$OUT/t8027-usb3-sram.bin" "$OUT/aop-ipad8b.bin" \
	"$OUT/agx-g11g-20G81.bin" "$OUT/sio-t8027.bin" "$FW_DIR/apple/"

cat <<EOF

Done. Firmware in $FW_DIR (do not commit or share it).

Wi-Fi and Bluetooth (BCM4378B1, board "mulana") are NOT fetched by this script.
The author copied them from the iPad's own iPadOS 27.2.1 (24B156) system volume
(read-only APFS mount from a booted Linux):
  System/Library/DriverExtensions/com.apple.DriverKit-AppleBCMWLAN.dext/Firmware/C-4378__s-B1/
  usr/share/firmware/bluetooth/BCM4378B1_*_PCIE_MulanA_*
renamed to brcmfmac4378b1-pcie.apple,mulana.* and brcmbt4378b1-apple,mulana-*.
See docs/03-firmware.md. The first boots work without them.
EOF
