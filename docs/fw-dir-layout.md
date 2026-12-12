# `FW_DIR` layout

`FW_DIR` (default `./fw` in the repository root) holds the device-specific and Apple-derived files
that go into the initramfs. Nothing in it is ever committed. It is filled by
`scripts/fetch-firmware.sh` and, for the root map, by the install procedure. It is read by
`scripts/build/build-initramfs.sh` (called by `pack.sh`), which mounts it read-only.

    $FW_DIR/
      apple/j417-mtfw.bin          touch controller op list
      apple/t8027-usb3-sram.bin    USB3 PHY SRAM table
      brcm/                        Wi-Fi and Bluetooth firmware (BCM4378B1, board "mulana")
      a12z-root.extents            map of the root image on the internal NVMe

| Path | Ends up in the initramfs as | Made by | Without it |
|---|---|---|---|
| `apple/j417-mtfw.bin` | `/lib/firmware/apple/j417-mtfw.bin` | `firmware/mtfw.py` from `J417_Multitouch.im4p` (iPadOS 27.2.1, 24B156) | no touch |
| `apple/t8027-usb3-sram.bin` | `/lib/firmware/apple/t8027-usb3-sram.bin` | `firmware/usb3-sram.py` from the `AppleT8027TypeCPhy` kext of iPadOS 18.6.2 (22G100) | USB-C port without SuperSpeed |
| `brcm/` (copied recursively) | `/lib/firmware/brcm/` | renamed from your iPad's own iPadOS system volume: `brcmfmac4378b1-pcie.apple,mulana.{bin,clm_blob,txcap_blob}`, `brcmfmac4378b1-pcie.apple,mulana-GODF-{u,m}-{4.3,4.5}.txt`, `brcmbt4378b1-apple,mulana-{u,m}.{bin,ptb}` | no Wi-Fi, no Bluetooth |
| `a12z-root.extents` | `/etc/a12z-root.extents`, plus `/bin/a12z-dmlinear` | install procedure (extent dump of `a12z-root.img`) | initramfs stays in its shell on the USB ACM console; no switch to the Debian root |

Rules:

- Every entry is optional; `build-initramfs.sh` prints a note for each missing one and builds
  anyway.
- `a12z-root.extents` must contain a `store` line, an `ext4` line and `ext` lines in the format
  described at the top of `initramfs/a12z-dmlinear.c`; otherwise the build stops. It belongs to
  one device and one copy of the image: dump it again after anything moves the image file.
- Other files in `FW_DIR` are ignored.
- After changing anything in `FW_DIR`, run `pack.sh` again; `out/initramfs/CONTENTS.txt` lists
  what went in.

Not in `FW_DIR`: the iBSS and DeviceTree im4p files (`IBSS_IM4P`, `DT_IM4P` for `pack.sh`), the
GPU/SIO firmware and the personalised ticket (sent at boot time), and the AVD firmware (built from
source by `build-avd-fw.sh`).
