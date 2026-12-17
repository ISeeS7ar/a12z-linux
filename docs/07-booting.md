# 7. Booting Linux (manual DFU, plain RP2350 board)

This is the flow in which a computer sends all images on every boot. It is also the first boot of
a new installation and the fallback. Once it works, [08-stick.md](08-stick.md) moves the images
into the board's flash and onto the iPad, and no computer is needed any more.

> **Status:** `scripts/boot/boot.sh` has been run on the author's device from the pwned DFU onwards
> (iBSS upload, images, GPU/SIO firmware, `bootx`, ssh check): it booted Linux on the first try. What
> has **not** been tested is how you get there without the author's automated rig
> ([appendix-autodfu-rig.md](appendix-autodfu-rig.md)): DFU entered by buttons and a plain board
> without the rig's circuitry. The author regards these as equivalent and did not test them
> separately. Details in [../STATUS-boot.md](../STATUS-boot.md).

## 7.1 What you need

- The rig from [01-rig-hardware.md](01-rig-hardware.md), flashed with the `usbliter8-t8027` passthrough
  firmware ([03-firmware.md](03-firmware.md#31-rp2350-exploit--passthrough-firmware-usbliter8-t8027)).
- Host tools and `scripts/boot/config.env` ([02-host-setup.md](02-host-setup.md)).
- Apple firmware in `$FW_DIR` (`scripts/fetch-firmware.sh`), built into the boot set's initramfs. The TSS
  stub (`scripts/make-ticket.sh stub`) is only needed for the optional hold step.
- A **boot set**: a directory `$IMAGES_DIR/<name>/` with

  | File | Content |
  |---|---|
  | `iBSS.patched.raw` | 22G100 iBSS, patched (`$FW_DIR/out/iBSS.patched.raw`, SHA-256 `c5929850...`) |
  | `devicetree.img4` | 24B156 DeviceTree as `rdtr` IMG4 (signed with the borrowed `0x8015.im4m` from HoolockLinux/docs; works only because the iBSS check is patched) |
  | `trustcache.img4` | empty trustcache as `rtsc` IMG4, sent with `firmware` |
  | `kernelcache.img4` | `rkrn` IMG4: m1n1 + bootargs + device tree blob + `Image.gz` + initramfs |
  | `BOOTARGS.txt` | optional, printed for reference |

  `scripts/build/pack.sh` produces exactly this directory as `out/boot/<BOOTSET>/`
  ([04-building.md](04-building.md#49-boot-set-packsh)); set `IMAGES_DIR` in `config.env` to
  `<repository>/out/boot`. The boot arguments and the speaker switch are described there too.

### On the iPad

- Model: iPad Pro 11" 2nd generation, `iPad8,9`, board J417, CPID `0x8027`. Other A12X/A12Z models are not
  tested.
- iPadOS: the author's iPad runs **iPadOS 27.2.1 (24B156)** (earlier a 27.0 beta). The installed version
  does not matter for the tethered iBSS. It matters only for the optional ticket (hold step), which
  needs Apple to still sign 24B156.
- Unlock it once after a restart (AFU) if you want iPadOS to appear on USB as `05ac:12ab`; the exploit
  itself works before the first unlock too (exploits before the first unlock succeeded).
- Charge it first: the battery drains on the rig.
- The Debian root needs a one-time APFS volume with the root image (see the storage docs); initramfs-only
  boot sets do not.

## 7.2 Step by step

### 1. Put the iPad into DFU

The author never entered DFU by buttons. The following is the generally known sequence for iPads with
Face ID (no Home button), **not taken from the author's logs**:

1. Connect the iPad directly to the computer with a USB-C cable.
2. Press and release **volume up**, then press and release **volume down**.
3. Press and hold the **top button** until the screen goes black.
4. Keep holding the top button and additionally hold **volume down** for 5 seconds.
5. Release the top button and keep holding volume down for about 10 more seconds.
6. The screen stays black. The computer now sees `05ac:1227`. Check with

   ```sh
   irecovery -q        # expect "MODE: DFU"
   ```

   If the Apple logo appears you held too long; start again. Send nothing else to the device.

### 2. Move it to the board and start the board

Do this in this order so that the firmware's first look at the USB-A port finds a DFU device:

1. Board unplugged from the computer (not powered).
2. Unplug the iPad from the computer and plug it into the board's USB-A port.
3. Plug the board into the computer.

The board boots (LED blinking orange, about 2 s), finds the DFU device, runs the exploit (LED blue, about
1 s), and on success turns green and starts the passthrough. Within a few seconds the computer sees
`05ac:1227` with `PWND:[usbliter8]` in the serial:

```sh
irecovery -q        # MODE: DFU, PWND: [usbliter8] (field names as printed by irecovery)
```

If instead `2e8a:4747` appears (and the LED is red), the exploit failed: go to section 7.4.

The order "iPad in DFU first, then start the board" is the situation of the author's tested flow (there
the passthrough firmware is flashed while the iPad already waits in DFU). Upstream's order (board already
running, then plug the iPad in) should also work, because the firmware waits for a device. Not documented
for this iPad: whether it stays in DFU during the seconds it is unplugged; if the screen lights up, start
over at step 1.

### 3. Boot

```sh
scripts/boot/boot.sh <bootset-name>
```

Expected output (abridged; times from the author's logs for the same steps):

```
[..] waiting for the board: iPad in DFU on the USB-A port, board on this computer
[..] pwned DFU: CPID:8027 ... PWND
[..] iBSS uploaded: 2462312 bytes, chunk 2048, ~14 s       (full speed proxy)
[..] request 8: ack
[..] request 6: USBError(...) (expected for 6)
     ... irecovery -q output, MODE: Recovery (about 4 s later)
[..] send devicetree.img4 rc=0
[..] cmd devicetree rc=0
[..] mode after devicetree: Recovery
[..] send trustcache.img4 rc=0
[..] cmd firmware rc=0
[..] mode after firmware: Recovery
[..] bootx_hold
[..] send kernelcache.img4 rc=0                          (15 MB, ~59 s)
BOOTX rc=0
[..] ssh up
 <uptime output>
A12Z_UP ssh
```

What happens:

1. `send-ibss.py` waits up to 120 s for the pwned DFU device (after the first sighting it waits 4 s and
   looks again, because the passthrough re-enumerates), uploads the iBSS by DFU_DNLOAD in 2048-byte
   control transfers (`--chunk 192` if the upload stalls; that was the size until 2026-12-14 and
   took about 51 s), sends a zero-length DNLOAD, then requests 8 and 6. Request 6 normally ends in a pipe
   error; that is expected.
2. Up to 45 s for iBSS recovery (`05ac:1281`).
3. `irecovery -f devicetree.img4` + `-c devicetree`, `-f trustcache.img4` + `-c firmware`, after each command a
   check that iBoot is still in Recovery.
4. Hold step, only if `HOLDCMD` is set (off by default; the kernel loads the GPU and SIO firmware
   itself). With `HOLDCMD=scripts/boot/hold-gfx-sio.sh` it fetches your APTicket on the first boot
   ([03-firmware.md](03-firmware.md#33-per-device-apticket-optional)) and sends the GPU firmware (20G81)
   and the SIO firmware (24B156) as personalised IMG4s, each with `-c firmware`; iBoot then loads them
   and the drivers keep that. The IMG4s are built again only when the im4p or the ticket changed. Its
   log lines (`HOLDCMD start`, `gfx send rc=0`, ... `HOLDCMD rc=0`) then appear after `bootx_hold`.
5. `-f kernelcache.img4`, then `irecovery -c bootx`: m1n1 starts, then Linux, the initramfs maps the root
   image and switches to Debian. The kernelcache must come after the firmware: each firmware upload
   replaces iBoot's load buffer, and with an overwritten kernelcache `bootx` does nothing and the iPad
   stays in recovery with the backlight on.
6. The script polls ssh every 2 s, up to 90 times. From the 30th poll on, every 10th poll asks the USB
   console whether it is still the initramfs (`A12Z_UP initramfs`, exit 3: Linux runs but did not switch to
   the root file system).

Typical duration (derived from the author's step timings, without AutoDFU): about 2 minutes from PWND to
`bootx`, plus the Linux boot until ssh answers (the optional hold step adds about 1 minute); the author's
total for a good automated run with the hold step was about 5 minutes including about 30 s of AutoDFU.

Success rate: on the author's rig about 60 % of exploit attempts succeed (failures show the status device).
The rate for DFU entered by buttons is unknown.

### 4. While Linux runs

- The passthrough stays active and keeps forwarding the iPad's Linux USB gadget (console
  `/dev/cu.usbmodema12z_dwc21` on macOS).
- The iPad keeps draining its battery slowly on the rig.
- The root image lives inside an APFS volume: never let Linux write to APFS and never move `a12z-root.img`
  in iPadOS. The root switch can be prevented with the boot argument `a12z_root=0`, or within the first
  10 s with `touch /tmp/noroot`; `a12z_root_wait=0` skips that wait (see the storage docs).

## 7.3 Booting again

Every boot starts from DFU. Leave Linux (shut down, or a force restart of the iPad: volume up, volume down,
hold the top button), let it boot iPadOS, then repeat 7.2 from step 1, including restarting the board
(unplug it and plug it in again once the iPad is in DFU on its USB-A port). A board that is still in
passthrough mode does not exploit again: when it sees an already pwned DFU or a non-DFU Apple device it only
proxies.

With `panic=0` a crashed Linux stays hung; only a force restart gets the iPad back.

The fully automatic reboot from a running Linux (watchdog + AutoDFU) needs the optional rig, see
[appendix-autodfu-rig.md](appendix-autodfu-rig.md#a3-automated-boot).

## 7.4 When the exploit fails

The computer sees `2e8a:4747` and `boot.sh` prints `EXPLOIT-FAILED` (exit 4) with the firmware's ring log.

1. Do not send anything to the iPad (no `irecovery` commands, no DFU_CLR_STATUS/DFU_ABORT).
2. Force restart the iPad (volume up, volume down, hold the top button until the Apple logo), or wait: the
   author's rule is to allow up to 90 s for the iPad to boot iPadOS by itself.
3. Put it into DFU by hand again, and restart the board with the iPad in DFU on its USB-A port (7.2 step 2).

On the author's rig a failed attempt was simply followed by a new AutoDFU from the hung DFU, without a
force restart; that path needs the PD hardware. Whether a hung DFU can be left by a force restart
every time was not tested by the author. More in [troubleshooting.md](troubleshooting.md).

## Keyboard cover, restart and power-off

**Smart Connector keyboard.** Since 2026-12-16 the kernel has a driver for keyboards on the Smart Connector
(`linux-0162`, `drivers/hid/apple-sc`). It talks to the Orion ID bus controller on I2C and speaks the accessory
protocol on the ID bus: identification, the accessory's HID endpoint as a Linux HID device, the reads from
the accessory's authentication coprocessor and the iAP2 identification the accessory waits for before it
sends keys. Nothing is verified on the host side; the accessory only needs to see the exchange.

- Tested with a Logitech Combo Touch (046d:d111): typing, media keys, touchpad through `hid-multitouch`,
  keyboard backlight as the LED `smartconnector::kbd_backlight` (UPower offers it to the desktop), hot-plug,
  sleep and wake with the keyboard attached.
- For that keyboard the driver corrects the HID descriptor: the touchpad's contact numbering and its single
  click button, the Y axis (it counts from the bottom), the key at the top left (sends "Menu", declared as
  Escape) and the lock key (sends "Power", declared as screen lock). Other keyboards get none of this and
  have not been tried.
- The Magic Keyboard uses the connector's fast UART link (HSAID) instead. That path is in the driver, off
  unless booted with `apple_sc.hsaid=1`, and has never run against hardware.
- `apple_sc.stage=` limits what the driver does: 0 probe only, 1 detection, 2 accessory power, 3 (default)
  the accessory link and HID. `-DA12Z_NO_SMART_CONNECTOR` in `DTS_DEFS` leaves the nodes out of the device
  tree. With the Smart Connector enabled, the I2C bus it shares with the speaker amplifiers runs at 400 kHz.
- While a keyboard is attached the driver polls it about ten times per second; what that costs in power has
  not been measured.

**Cover.** The cover's hall sensor is reported as a lid switch (`linux-0160`, `-DA12Z_NO_HALL` to leave it
out): closing the cover suspends, opening it wakes.

**Restart.** `systemctl reboot` restarts through the watchdog. The iPad then boots iPadOS, or the board
boots Linux again if it is set up for that ([08-stick.md](08-stick.md)).

**Full brightness is register value 1900, not 2047.** The device tree limits the backlight
(`max-brightness`, `linux-0164`): light and power double about every 256 steps, and the top of the
register range draws about 6 W more than a dark screen, more than iPadOS uses for its full brightness.
The limit was set by power draw, not with a luminance meter.

**Power-off does not stay off.** `systemctl poweroff` runs through `macsmc-reboot` (`linux-0163`,
`-DA12Z_NO_SMC_POWEROFF` to leave it out), which follows what iPadOS does on this machine according to its
kernel: with USB power present it sets the "power-off simulation" value in one byte of the PMU scratchpad
(the shutdown flag at 0x500f, the only PMU byte Linux ever writes) and restarts, so that iBoot would stay dark
until the button is pressed; without USB power it asks the SMC to power off. On the author's device, always
with USB power attached, the iPad restarts into iPadOS instead. The cause is not known; the tethered boot
through DFU is the suspect. Power-off without USB power attached has not been tried.

## Variable refresh rate (experimental)

The internal panel is a ProMotion panel: a frame can be held for up to 41.7 ms, which gives 24 to
120 Hz in steps of 4.17 ms. The display driver can do this per frame (`linux-0146`). It is off by
default.

Switch it on in the driver, either until the next boot:

    echo 1 > /sys/module/apple_h11p/parameters/vrr

or for every boot by adding `apple_h11p.vrr=1` to the kernel command line (`EXTRA_BOOTARGS` of
`pack.sh`). The connector then reports `vrr_capable` and the driver follows the CRTC property
`VRR_ENABLED`.

In GNOME, as the desktop user:

    gsettings set org.gnome.mutter experimental-features "['variable-refresh-rate']"

then log out and in again. Settings → Displays now has a switch for the variable refresh rate;
switching it off there returns to the fixed 120 Hz mode. `/sys/kernel/debug/dri/1/vrr_state` (the
number may differ) shows whether it is active and how long the current frame is.

What to expect:

- Mutter 48 uses VRR only while one window covers the whole screen (a video or a game in full
  screen). The normal desktop stays at 120 Hz.
- Measured with a still full-screen picture at fixed brightness: about 1.3 W at 24 Hz against 2.3 W
  at 120 Hz. Sleep power is unchanged.
- Firefox draws at 60 instead of 120 frames per second while VRR is active, and not in step with
  the panel, which can show as slight judder. Chrome is reported to run well.
- There is no overdrive or brightness compensation per frame length, and the panel charge balance is
  only a rough stand-in for what the firmware does on iPadOS. Flicker, a brightness step between
  frame lengths and image retention have not been evaluated. If you see any of these, raise
  `/sys/module/apple_h11p/parameters/vrr_min_hz` (for example to 48 or 60) or switch VRR off.
- The other parameters under `/sys/module/apple_h11p/parameters/vrr_*` are described in the patch.

