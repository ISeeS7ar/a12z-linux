# Troubleshooting

## Hard rules

These come from failures on the author's device. Follow them.

1. **Never send `DFU_CLR_STATUS` (request 4) or `DFU_ABORT` (request 6) to a pwned DFU device as a
   "reset" or recovery attempt.** On the author's iPad it ended the session: the iPad was off USB for more
   than 100 s and only came back after a force restart and a cable replug. (The request 6 that
   `send-ibss.py` sends right after request 8 is part of the patched handler's boot sequence, after the jump
   into the iBSS; it is expected to fail with a pipe error.)
2. **After a failed probe, give the iPad up to 90 s to boot iPadOS by itself** and check for `05ac:12ab`
   before doing anything else. Only force restart if it still hangs and no gentler way is left.
3. **Never restore the iPad** to recover from a boot problem; nothing in this flow writes to its boot chain.
4. **Do not flash the passthrough firmware while the iPad hangs or is off the bus.** A freshly started
   passthrough stays invisible to the computer until an iPad answers on the USB-A port, and then the board
   cannot be reached by `picotool`. Use the BOOTSEL button in that case.
5. **Never let Linux write to the iPad's APFS volumes, and never move the root image** `a12z-root.img` from
   iPadOS: the extent list baked into the initramfs would no longer match.
6. **Keep the ticket and logs private**: the APTicket, `.shsh` files, idevicerestore logs and `irecovery -q`
   output contain device identifiers.

## Symptoms

| Symptom | Likely cause / what to do |
|---|---|
| `irecovery -q` does not show `MODE: DFU` after the button sequence | Timing of the sequence; if the Apple logo appeared you held too long. Repeat. The iPad must be connected to the computer while you do it. |
| Board on the computer, nothing appears on USB at all | Expected while no iPad answers on the USB-A port: the passthrough firmware only becomes visible after it has seen an iPad. Check the USB-A cable and that the iPad is still in DFU (screen black). |
| `2e8a:4747` appears, LED red, `boot.sh` exit 4 `EXPLOIT-FAILED` | The exploit failed ("cannot re-discover the device after the exploit!" in the ring log). On the author's rig this happens in about 40 % of attempts; the cause was not investigated. Manual flow: force restart, DFU again, restart the board ([07-booting.md](07-booting.md#74-when-the-exploit-fails)). If it fails every time after button DFU, see the DFU layout note in [03-firmware.md](03-firmware.md#build-options). |
| The board proxies the iPad but never exploits (no PWND, the computer sees a normal iPad or recovery device) | The firmware saw a non-DFU Apple device first and went straight to passthrough. Put the iPad into DFU and restart the board afterwards. |
| `05ac:1227` without `PWND` | Not exploited; the firmware is not the passthrough build, or it saw the iPad before it was in DFU. |
| PWND ok, but transfers to the iPad fail / no EP0 answer | Ground or connector problem (the author once lost four attempts to a loose GND wire). |
| `IBSS-NO-RECOVERY` | The iBSS did not come up within 45 s. Check that the boot set's iBSS is the patched **22G100** one (SHA-256 `c5929850...`). The 24B156 iBSS starts iBoot but never m1n1. |
| `FELL-OFF-AFTER-devicetree` / `-firmware` | iBoot left recovery after a command; the iPad usually reboots to iPadOS. Wait up to 90 s, then start again from DFU. |
| Upload of the kernelcache fails with "Kernelcache image not valid" | iBoot rejects a kernelcache whose size is a multiple of 64; repack with one more blank in the bootargs. |
| After `bootx` the iPad sits in recovery with the backlight on | The kernelcache was sent before the GPU/SIO firmware, which overwrote it. `boot.sh` and `runboot.sh` send it after the hold step; a custom HOLDCMD must not send it earlier. |
| `no shsh` in the hold step | The TSS request failed: no TSS stub (`scripts/make-ticket.sh stub`), no network, or Apple no longer signs 24B156. The hold step is optional: leave `HOLDCMD` empty (the default) and the kernel loads the GPU and SIO firmware itself. |
| dmesg: `firmware not preloaded and no apple/agx-g11g-20G81.bin` (or `apple/sio-t8027.bin`); no GPU or no sound card | The Mach-O is not in the initramfs: run `scripts/fetch-firmware.sh` (it puts both into `$FW_DIR/apple/`), then `pack.sh` again; `out/initramfs/CONTENTS.txt` lists them. |
| GPU crashes with an SError in Linux | Wrong GPU firmware: it must be `armfw_g11g.im4p` from **20G81** (iPadOS 16.6.1); 18.x and 27.x firmware crash. |
| `A12Z_UP initramfs` | Linux runs but did not switch to the root image (missing APFS volume/root image, or the switch was aborted). Use the USB console. |
| `A12Z_DOWN` but the screen shows Linux | ssh not reachable: Wi-Fi firmware missing, changed DHCP address, or no key login. Use the USB console (`/dev/cu.usbmodema12z_dwc21`, `scripts/boot/acmslow.py`). |
| Stick firmware: `2e8a:4747` appears right after the green LED | Normal: after `bootx` the passthrough shows its status device until Linux brings USB up. |
| Stick firmware: m1n1 prints "Chainload failed", iPadOS starts 15 s later | No `A12ZBOOT` volume at the block the first stage was built with, or no `.bin` on it. See [08-stick.md](08-stick.md#85-if-it-does-not-boot). |
| `picotool info`: "Block loop is not valid", the AutoDFU runner says "did not enter BOOTSEL" | A smaller firmware was loaded over the 2 MB stick firmware. `picotool erase`, then load again. |
| Linux crashed and is frozen | With `panic=0` it stays hung. Force restart the iPad. |
| The board does not answer `picotool` | If it shows `2e8a:4747` or a proxied `05ac:12xx`, the vendor request `0x40/0x48/0x3838/0x3838` puts it into BOOTSEL (the AutoDFU runner does this). Otherwise hold BOOTSEL while plugging it in. A passthrough board without an iPad reboots into BOOTSEL by itself after 420 s. |
| The battery runs down during long sessions | The rig only supplies about 0.5 A. Charge between sessions. |

## AutoDFU rig only

| Symptom | What to do |
|---|---|
| CC1 constant about 3.05 V, no sink found (`status`, "CC estimate") | Plug orientation: rotate the USB-C plug by 180 degrees. |
| `RebootFreeDfuError` | AutoDFU not verified within 240 s. Check orientation and CC wiring; VBUS recovery (60 s on / 10 s off via the wrapper) helped after probe errors. |
| `RuntimeError('RP2350 ...` | BOOTSEL or the CDC port was not reached; the next try usually copes. |
| `status_device` | Exploit failed; the scripts retry with a fresh AutoDFU from the hung DFU (no force restart needed). |
| Permanent SE1 on the USB-A side | D+/D- swapped between breakout and USB-A port. |

Details: [appendix-autodfu-rig.md](appendix-autodfu-rig.md).
