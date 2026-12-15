# 3. Firmware: the RP2350 exploit firmware and Apple's firmware

Two things are needed before the first boot:

1. the exploit/passthrough firmware for the RP2350 board (you build it),
2. a handful of Apple files, downloaded by you from Apple's CDN (this repository ships none).

A per-device APTicket is no longer needed: the kernel loads the GPU and SIO firmware itself
([3.3](#33-per-device-apticket-optional) describes the older way through iBoot).

## 3.1 RP2350 exploit + passthrough firmware (`usbliter8-t8027`)

Source: the repository `Pauli1Go/usbliter8-t8027`, a fork of
[burnegg/usbliter8-t8027](https://github.com/burnegg/usbliter8-t8027) (upstream base commit
`05e3a8dbfff068758a6dbafa8d28e683f5d34590`), branch `passthrough`. On top of upstream it carries:

- the T8027 handler-slot fix (without it every custom request hits the ROM handler),
- the `CUSTOM_READBACK` request,
- the passthrough: after a successful exploit the board exposes the pwned iPad on its own USB-C port, so
  `irecovery` and the scripts here work without moving a cable; on failure it exposes a status device
  `2e8a:4747` with a ring log,
- the rig glue (GPIO7/8/10, see [01-rig-hardware.md](01-rig-hardware.md#gpio7-gpio8-gpio10-must-stay-unconnected)).

### What the firmware does on its own after power-up

1. Sets the clock to 264 MHz, sets GPIO8 low / GPIO7 input / GPIO10 high, waits 2 s (upstream: this delay
   matters for reliability), LED steady orange.
2. Waits for a USB device on the USB-A port.
3. Identifies it. If it is an Apple DFU device with CPID `0x8027` that is not yet pwned, it runs the
   T8027 exploit at once (upstream: 0.7-1.2 s), then re-discovers the device up to `REDISCOVER_ATTEMPTS`
   times, 1 s apart.
   - Success (serial contains `PWND:[usbliter8]`): **passthrough**. The computer sees the iPad as
     `05ac:1227`, later as iBSS recovery `05ac:1281`.
   - Failure ("cannot re-discover the device after the exploit!" or similar): **status device**
     `2e8a:4747`. It answers two vendor requests: `0xC0/0x47/0x3838/0x3838` (read 4096 bytes of ring log)
     and `0x40/0x48/0x3838/0x3838` (reboot into BOOTSEL).
   - Already pwned DFU, or an Apple device that is not in DFU (for example iBSS recovery, or a normally
     booted iPad): straight to passthrough without exploiting.
4. While proxying it polls the iPad; when the iPad is gone it shows the status device and waits for it
   to come back (for example as iBSS recovery).
5. Self-rescue: 420 s without an iPad, or 600 s of failed attach, and the board reboots into BOOTSEL.

Consequence for the manual flow: the iPad must already be **in DFU** when the firmware first sees it.
If it first sees a normally booting iPad, it switches to plain passthrough and will not exploit a later DFU
until the board is restarted.

A build with `-DUSBLITER8_STICK=1` additionally boots the iPad from images in its own flash after
the exploit, see [08-stick.md](08-stick.md) and the firmware's README. Without that option the
firmware behaves as described here.

### Build options

The author's working image was configured with exactly this (recorded command line; the image is
`build-pt264/usbliter8.uf2`, SHA-256 `4413db1b8e1bb60a803028a1c2d853cf49bf536df8c165d42b6f1032193ec376`):

```sh
export PICO_SDK_PATH=$HOME/pico-sdk                     # Pico SDK 2.2.0
cd usbliter8-t8027
cmake -S . -B build-pt264 -G Ninja \
  -DPICO_BOARD=waveshare_rp2350_usb_a \
  -DPICO_TOOLCHAIN_PATH=<ARM GNU toolchain 15.2.Rel1>/arm-none-eabi \
  -DUSBLITER8_RP2350_SYS_KHZ=264000 \
  -DUSBLITER8_PASSTHROUGH=1 \
  -DUSBLITER8_RUN446_DEMOTE_CHECK=0 \
  -DREDISCOVER_ATTEMPTS=30
cmake --build build-pt264 -j8                            # -> build-pt264/usbliter8.uf2
```

| Option | Value | Why |
|---|---|---|
| `PICO_BOARD` | `waveshare_rp2350_usb_a` | the board; selects `boards/waveshare_rp2350_usb_a.cmake` (PIO-USB on GPIO12/13) |
| `USBLITER8_PASSTHROUGH` | `1` | proxy + status device; without it the board only runs the exploit and the computer never sees the iPad through it |
| `USBLITER8_RP2350_SYS_KHZ` | `264000` | upstream default for T8027; 216 MHz passthrough builds reached PWND only 1 of 5 times. The firmware drops to 156 MHz after the first exploit stream. Upstream warns this overclock carries a stability risk. |
| `USBLITER8_RUN446_DEMOTE_CHECK` | `0` | default is 1, which sends a demote request and readbacks after the exploit (an earlier test); not used for booting |
| `REDISCOVER_ATTEMPTS` | `30` | default 10; more time for the iPad to re-enumerate after the exploit |
| `T8027_RELAY_DFU_LAYOUT` | default `1` | memory layout of DFU entered via the USB-PD VDM (the author's AutoDFU rig). See the warning below. |
| `USBLITER8_WRAPPER_VBUS` | always `1` (hard-coded) | rig glue on GPIO7/8/10; harmless on a plain board if nothing is connected to those pins |

The same build is meant for the plain board and for the AutoDFU rig. Whether a fresh build is
byte-identical to `4413db1b...` depends on the SDK and toolchain; not verified.

> **Untested: DFU entered by buttons.** The T8027 exploit depends on the SecureROM's memory layout,
> which differs between ways of entering DFU. Upstream's porting notes say DFU entered via the USB-PD
> VDM shifts early heap allocations by -0x200 bytes against the "fallback" DFU entered when LLB/storage
> validation fails, and that **physical button-triggered DFU has not been directly tested**. The author
> only ever entered DFU via the VDM. If the exploit fails every time after entering DFU by buttons, the
> layout may be the cause. `-DT8027_RELAY_DFU_LAYOUT=0` selects the fallback layout; whether either
> layout matches button DFU is unknown. Report your result.

### Toolchain

- Pico SDK **2.2.0** (commit `a1438dff1d38bd9c65dbd693f0e5db4b9ae91779`):
  `git clone -b 2.2.0 https://github.com/raspberrypi/pico-sdk ~/pico-sdk && cd ~/pico-sdk && git submodule update --init lib/tinyusb`
- A **complete** ARM GNU toolchain. Homebrew's `arm-none-eabi-gcc` formula lacks newlib and libstdc++ and
  the link fails. The author's builds used ARM GNU Toolchain **15.2.Rel1**; the a12z-autodfu README
  suggests the cask `brew install --cask gcc-arm-embedded` (it names 15.3.rel1 in
  `/Applications/ArmGNUToolchain`). The exploit builds were only made with 15.2.Rel1.
- CMake, Ninja, picotool.
- On a fresh macOS the SDK host tool `pioasm` may fail on missing libc++ headers; build it once with
  `CPLUS_INCLUDE_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/usr/include/c++/v1` set, then
  run the ARM build without that variable.

### Flashing

1. Hold the board's BOOTSEL button while plugging it into the computer (it appears as volume `RP2350`).
2. `picotool load -v -x build-pt264/usbliter8.uf2` (load, verify, run), or copy the UF2 to the volume.

Later reflashes: while the board shows the status device `2e8a:4747` or the proxied iPad `05ac:12xx`, the
vendor request `0x40/0x48/0x3838/0x3838` puts it into BOOTSEL; otherwise use the BOOTSEL button. A freshly
started passthrough firmware is **invisible to the computer until an iPad answers** on the USB-A port, so
`picotool reboot` cannot reach it then.

The AutoDFU wrapper firmware (`a12z-autodfu`) is only needed for the optional rig, see
[appendix-autodfu-rig.md](appendix-autodfu-rig.md#a2-building-and-flashing-the-autodfu-wrapper).

## 3.2 Apple firmware

Run:

```sh
FW_DIR=./fw BADAPPLE_DIR=/path/to/badapple scripts/fetch-firmware.sh
```

It uses `ipsw download ipsw` partial downloads (only the named files are pulled out of the IPSW on Apple's
CDN, never a whole IPSW), verifies every file against the SHA-256 of the author's copies and converts what
needs converting. Nothing it produces may be committed or redistributed.

| File | Build | Recorded command (as used by the author) | Use |
|---|---|---|---|
| `Firmware/dfu/iBSS.j417.RELEASE.im4p` | **22G100** (iPadOS 18.6.2, iBoot-11881.140.96) | `ipsw download ipsw --device iPad8,9 --version 18.6.2 --pattern '^Firmware/dfu/iBSS.j417.RELEASE.im4p$' -y` | the boot stage. The 24B156 iBSS ("mBoot-20457") never starts m1n1. |
| `BuildManifest.plist`, `Firmware/all_flash/DeviceTree.j417ap.im4p` | **24B156** (iPadOS 27.2.1) | `ipsw download ipsw --device iPad8,9 --build 24B156 --pattern '^(BuildManifest.plist\|Firmware/all_flash/DeviceTree.j417ap.im4p)$' -y` (originally run with `--latest`, which was 24B156 then) | Apple DeviceTree for the boot set; manifest for the ticket |
| `Restore.plist`, `Firmware/SmartIOFirmware_ASCv2.im4p` | 24B156 | `ipsw download ipsw --device iPad8,9 --build 24B156 --pattern '^(Restore.plist\|Firmware/SmartIOFirmware_ASCv2.im4p)$' -y` | SIO (audio/SPI DMA coprocessor) firmware; converted to `sio-t8027.bin`, which the kernel (`apple-sio`) loads itself |
| `Firmware/J417_Multitouch.im4p` | 24B156 | `ipsw download ipsw --device iPad8,9 --build 24B156 --pattern 'J417_Multitouch' -y` | touch controller op list |
| `Firmware/AOP/aopfw-ipad8baop.RELEASE.im4p` | 24B156 | `ipsw download ipsw --device iPad8,9 --build 24B156 --pattern '^Firmware/AOP/aopfw-ipad8baop.RELEASE.im4p$' -y` | firmware of the always-on processor (AOP), which owns the motion, light, compass and pressure sensors. Like GPU and SIO, the kernel loads the extracted Mach-O itself, so it needs no ticket |
| `kernelcache.release.ipad8b` | 24B156 | `ipsw download ipsw --device iPad8,9 --build 24B156 --pattern '^kernelcache\.release\.ipad8b$'` | only to extract `com.apple.driver.AppleT8027TypeCPhy` for the USB3 PHY table |
| `Firmware/agx/armfw_g11g.im4p` | **20G81** (iPadOS 16.6.1) | `ipsw download ipsw --device iPad8,9 --build 20G81 --pattern 'armfw_g11' -y` | GPU firmware; converted to `agx-g11g-20G81.bin`, which the kernel (`agx`) loads itself. The agx driver writes the 16.6.1 init-block format; 18.x and 27.x GPU firmware crash with an SError. |

Full IPSW URL recorded by the author (alternative source for the 20G81 files, about the whole iPad Pro
A12X/A12Z 16.6.1 restore image):
`https://updates.cdn-apple.com/2023SummerFCS/fullrestores/042-44203/03798F2B-E74B-439A-8F08-77DB3AF43691/iPad_Pro_A12X_A12Z_16.6.1_20G81_Restore.ipsw`.
No direct URLs for the 22G100 and 24B156 IPSWs are recorded; `ipsw download ipsw --device iPad8,9 --build <build> --urls` prints them.

Conversions done by the script (outputs in `$FW_DIR/out/`):

| Output | How | SHA-256 |
|---|---|---|
| `iBSS.raw` | `ipsw img4 im4p extract` (payloads are not encrypted, no keys needed) | `670ce54d...99fc` |
| `iBSS.patched.raw` | badapple `tools/iboot-image4-patch.py iBSS.raw iBSS.patched.raw`: replaces the first two instructions of `image4_validate_property_callback` (found via the "EKEY" anchor, walking back to `pacibsp`) with `mov w0,#0; ret`; patch site 0x2ee54 in 22G100. Needs `BADAPPLE_DIR` ([kieroid/badapple](https://github.com/kieroid/badapple), commit 06092a2). | `c5929850...a1f2` |
| `DeviceTree.j417ap.bin` | `ipsw img4 im4p extract` of the 24B156 DeviceTree | `f406adf9...00d6` |
| `J417_Multitouch.plist`, `j417-mtfw.bin` | `ipsw img4 im4p extract`, then `firmware/mtfw.py <plist> j417-mtfw.bin K1F19,7` (personality = ADT `hid-merge-personality`, 46 ops) | `7db726af...00e9` |
| `aop-ipad8b.bin` | `ipsw img4 im4p extract` of the AOP firmware (im4p `553b4dbb...4bc6`) | `39bcdea4...64f9` |
| `agx-g11g-20G81.bin` | `ipsw img4 im4p extract` of `armfw_g11g.im4p` (20G81), then `firmware/coproc.py gpu`: cuts the Mach-O out of the `rkosftab` container | `20ff8ed6...37fb` |
| `sio-t8027.bin` | `ipsw img4 im4p extract` of `SmartIOFirmware_ASCv2.im4p` (24B156; the payload already is the Mach-O, `firmware/coproc.py sio` only checks it) | `2ff1db55...6b28` |
| `t8027-usb3-sram.bin` | `ipsw kernel dec <kernelcache>`, `ipsw kernel extract <decompressed> com.apple.driver.AppleT8027TypeCPhy`, `firmware/usb3-sram.py <kext> t8027-usb3-sram.bin` (the script checks both hashes) | checked by `usb3-sram.py` |

`agx-g11g-20G81.bin` and `sio-t8027.bin` go into the initramfs (`/lib/firmware/apple/`). At probe the
drivers do what iBoot does when a ticket lists the firmware: copy `__TEXT` and `__DATA`, patch the
`__DATA` address into `__TEXT`, fill the patchbay (stack guard, SoC, revision, ASC bases), set the ASC
memory window and the boot address register. If iBoot did load the firmware (the register is locked),
they keep using that. The `.im4p` files themselves are only used by the optional hold step
(`scripts/boot/hold-gfx-sio.sh`).

### Which DeviceTree

The author's boot sets up to 550 used the **22G100** DeviceTree; from set 551 on, including the current
working set, the boot sets carry a `devicetree.img4` built from the **24B156** DeviceTree (SHA-256 of the
IMG4 `462351d3...`). Both booted. This documentation follows the current working set: **24B156**. The
22G100 DeviceTree can be fetched additionally with `WITH_22G100_DT=1`.

The iBSS is the 22G100 one in every working set. `scripts/build/pack.sh` takes
`$FW_DIR/out/iBSS.patched.raw` and the 24B156 DeviceTree from `$FW_DIR` by itself, so nothing has to be
copied by hand.

### Wi-Fi and Bluetooth firmware

Not downloaded from the CDN. The author took the BCM4378B1 (board `mulana`) files from the iPad's own
iPadOS 24B156 system volume, mounted read-only from a booted Linux (`losetup -r` on `nvme0n1p1`,
`mount -t apfs -o ro,vol=0`; exact commands not recorded):

- Wi-Fi: `System/Library/DriverExtensions/com.apple.DriverKit-AppleBCMWLAN.dext/Firmware/C-4378__s-B1/`,
  renamed to `brcmfmac4378b1-pcie.apple,mulana.{bin,clm_blob,txcap_blob}` and
  `brcmfmac4378b1-pcie.apple,mulana-GODF-{u,m}-{4.3,4.5}.txt`,
- Bluetooth: `usr/share/firmware/bluetooth/BCM4378B1_*_PCIE_MulanA_*`, renamed to
  `brcmbt4378b1-apple,mulana-{u,m}.{bin,ptb}`,

installed to `/lib/firmware/brcm/` (rootfs and initramfs). The renaming script used on the iPad is not part
of the sources. A first boot works without these files (no Wi-Fi; use the USB console).

## 3.3 Per-device APTicket (optional)

Not needed for a normal boot: the kernel loads the GPU and SIO firmware itself (since 2026-12-14). The
ticket only matters for the older hold step, where iBoot loads them instead
(`HOLDCMD=scripts/boot/hold-gfx-sio.sh`), for example to compare the two ways.

iBoot only loads coprocessor firmware (GPU `gfxf`, SIO `siof`) that is listed in a ticket (IM4M). Because the
iBSS's property callback is patched, the hashes in the ticket do not have to match (a 24B156 ticket loads the
20G81 GPU firmware), but the ticket itself must be a real one for **your** device.

```sh
scripts/make-ticket.sh stub      # once: TSS stub from the 24B156 BuildManifest (no device needed)
```

The fetch itself needs the iPad in (pwned) iBSS recovery, which only happens during a boot. It runs
automatically on the first boot with the hold step: `hold-gfx-sio.sh` calls `scripts/make-ticket.sh fetch` when the file
`$APTICKET` is missing. That runs, as recorded:

```sh
idevicerestore -t -C "$TICKET_WORK_DIR" "$TSS_STUB_DIR"
```

and copies `ApImg4Ticket` from the resulting `.shsh` (gzip-compressed plist) to `$APTICKET`. The stub
directory exists because `idevicerestore -t` insists that every file the manifest names is present: it
holds the real BuildManifest and Restore.plist and, for every manifest path, the real file if downloaded
and smaller than 50 MB, else an empty placeholder.

Caveats:

- **Privacy**: this contacts Apple's signing server (TSS) with your iPad's identifiers (ECID, nonce, board
  and chip IDs). The ticket, the `.shsh` and the idevicerestore log are device-bound: never commit or share
  them. The author approved this request explicitly for his device.
- **Signing window**: it only works while Apple still signs iPadOS 27.2.1 (24B156) for iPad8,9. When Apple
  stops, this step fails; no replacement is documented. Once fetched, the ticket keeps working for the
  tethered boot.
- Without a ticket, leave `HOLDCMD` empty (the default): the kernel loads both firmwares.
