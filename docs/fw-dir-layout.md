# `FW_DIR` layout

`FW_DIR` (default `./fw` in the repository root) holds the device-specific and Apple-derived files
that go into the initramfs. Nothing in it is ever committed. It is filled by
`scripts/fetch-firmware.sh` and, for the root map, by the install procedure. It is read by
`scripts/build/build-initramfs.sh` (called by `pack.sh`), which mounts it read-only.

    $FW_DIR/
      apple/j417-mtfw.bin          touch controller op list
      apple/t8027-usb3-sram.bin    USB3 PHY SRAM table
      apple/aop-ipad8b.bin         AOP (sensor coprocessor) firmware
      apple/agx-g11g-20G81.bin     GPU firmware (Mach-O)
      apple/sio-t8027.bin          SIO (audio DMA) firmware (Mach-O)
      brcm/                        Wi-Fi and Bluetooth firmware (BCM4378B1, board "mulana")
      a12z-root.extents            map of the root image on the internal NVMe

| Path | Ends up in the initramfs as | Made by | Without it |
|---|---|---|---|
| `apple/j417-mtfw.bin` | `/lib/firmware/apple/j417-mtfw.bin` | `firmware/mtfw.py` from `J417_Multitouch.im4p` (iPadOS 27.2.1, 24B156) | no touch |
| `apple/t8027-usb3-sram.bin` | `/lib/firmware/apple/t8027-usb3-sram.bin` | `firmware/usb3-sram.py` from the `AppleT8027TypeCPhy` kext of iPadOS 27.2.1 (24B156) | USB-C port without SuperSpeed |
| `apple/aop-ipad8b.bin` | `/lib/firmware/apple/aop-ipad8b.bin` | `ipsw img4 im4p extract` of `Firmware/AOP/aopfw-ipad8baop.RELEASE.im4p` (iPadOS 27.2.1, 24B156) | no accelerometer, gyroscope, compass, barometer or light sensors (auto-rotation and auto-brightness stop), unless the DTB is built with `DTS_DEFS=-DA12Z_NO_AOP` |
| `apple/agx-g11g-20G81.bin` | `/lib/firmware/apple/agx-g11g-20G81.bin` | `firmware/coproc.py gpu` from `armfw_g11g.im4p` (iPadOS 16.6.1, 20G81) | no GPU (software rendering), unless the optional hold step has iBoot load it |
| `apple/sio-t8027.bin` | `/lib/firmware/apple/sio-t8027.bin` | `firmware/coproc.py sio` from `SmartIOFirmware_ASCv2.im4p` (iPadOS 27.2.1, 24B156) | no audio, unless the optional hold step has iBoot load it |
| `brcm/` (copied recursively) | `/lib/firmware/brcm/` | renamed from your iPad's own iPadOS system volume: `brcmfmac4378b1-pcie.apple,mulana.{bin,clm_blob,txcap_blob}`, `brcmfmac4378b1-pcie.apple,mulana-GODF-{u,m}-{4.3,4.5}.txt`, `brcmbt4378b1-apple,mulana-{u,m}.{bin,ptb}` | no Wi-Fi, no Bluetooth |
| `a12z-root.extents` | `/etc/a12z-root.extents`, plus `/bin/a12z-dmlinear` | install procedure (extent dump of `a12z-root.img`) | initramfs stays in its shell on the USB ACM console; no switch to the Debian root |

Rules:

- Every entry is optional; `build-initramfs.sh` prints a note for each missing one and builds
  anyway.
- `a12z-root.extents` must contain a `store` line, an `ext4` line and `ext` lines in the format
  described at the top of `initramfs/a12z-dmlinear.c`; otherwise the build stops. It belongs to
  one device and one copy of the image: dump it again after anything moves the image file.
- Other files in `FW_DIR` are ignored by the initramfs build.
- After changing anything in `FW_DIR`, run `pack.sh` again; `out/initramfs/CONTENTS.txt` lists
  what went in.

`scripts/fetch-firmware.sh` also keeps its downloads here, one directory per iPadOS build
(`22G100__iPad8,9/`, `24B156__iPad8,9/`, `20G81__iPad8,9/`), and its conversions in `out/`.
`pack.sh` takes `out/iBSS.patched.raw` and the 24B156 DeviceTree from there, and the optional hold
step takes the GPU and SIO `.im4p` from there. `fetch-firmware.sh` copies the touch, USB3, AOP, GPU and
SIO files into
`apple/` itself; `brcm/` and `a12z-root.extents` are yours to add.

Not in `FW_DIR`: the personalised ticket of the optional hold step (see `scripts/boot/config.env.example`) and the AVD firmware
(built from source by `build-avd-fw.sh`).
