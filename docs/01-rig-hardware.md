# 1. Exploit rig hardware

Every boot of Linux on the iPad Pro 11" (2nd gen, 2020, A12Z/T8027, board J417, `iPad8,9`) is
tethered: the iPad is put into DFU, an RP2350 board runs a checkm8-class SecureROM exploit
(usbliter8, T8027 port) over USB, and then forwards the "pwned" iPad to your computer, which sends
the boot images. Nothing on the iPad is modified; iPadOS keeps booting normally.

This page describes the **simple rig**: a stock RP2350 board and ordinary cables, DFU entered by hand.
The author's own rig adds USB-PD circuitry so that DFU can be entered without touching the iPad; it is
described in [appendix-autodfu-rig.md](appendix-autodfu-rig.md).

> Status: the author enters DFU and powers the iPad **through the AutoDFU rig**. The simple rig below
> uses the same board and the same exploit firmware, but a board without the rig's circuitry and DFU
> entered by buttons have not been run by the author. See [../STATUS-boot.md](../STATUS-boot.md).

## 1.1 Parts

| Part | Notes |
|---|---|
| **Waveshare RP2350-USB-A** | RP2350A, 2 MB flash, WS2812 RGB LED on GPIO16, USB-A host port wired to GPIO12 (D+) / GPIO13 (D-). This is the board the author uses and the one upstream usbliter8 recommends. Pico SDK board name `waveshare_rp2350_usb_a`. |
| USB cable: board USB-C <-> computer | Powers the board and carries the passthrough to the computer. No hub is documented in the author's setup. |
| USB cable: board USB-A <-> iPad USB-C | An ordinary USB-A to USB-C cable. Keep it short (upstream advice for the exploit side). |
| Computer | The author uses a Mac (Apple Silicon, macOS, Homebrew). See [02-host-setup.md](02-host-setup.md). |
| Optional: a second USB-C cable | To connect the iPad directly to the computer while entering DFU and to check it with `irecovery -q`. |

No soldering and no extra components are needed for the simple rig.

### About the board's R13 resistor

The upstream usbliter8 README says the RP2350-USB-A's on-board D+ pull-up (R13) may *optionally* be
removed. The author kept R13: the passthrough firmware is written for it ("the USB-A port's pull-up
(R13) hides unplugs", so the firmware detects a gone iPad by polling it). Leave R13 in place.

## 1.2 Connections

```
computer USB port  ==== USB-C ====  [Waveshare RP2350-USB-A]  USB-A port ==== USB-A to USB-C cable ==== iPad
                                       runs the usbliter8-t8027
                                       passthrough firmware
```

- The board's own USB-C port goes to the computer. That is where the computer sees, depending on the
  state: the board in BOOTSEL (for flashing), the proxied iPad (`05ac:1227` DFU with `PWND:[usbliter8]`
  in its serial, later `05ac:1281` iBSS recovery), or the firmware's status device `2e8a:4747` after a
  failed exploit.
- The iPad hangs on the board's USB-A port. Both sides of the proxy run at USB full speed (12 Mbit/s);
  uploads are therefore slow (about 1 minute for the iBSS and again for the kernel).

### Power for the iPad

On the plain board the iPad gets 5 V from the board's USB-A port, as in upstream's standard setup.
Not documented by the author: how the RP2350-USB-A's USB-A VBUS is supplied and how much current it
can deliver. Expect the iPad to draw roughly 0.5 A (measured on the author's rig under Linux) and the
battery to drain slowly while it is on the rig; start with a charged iPad.

A USB-A to USB-C cable presents the iPad with the standard "default USB power" pull-up on CC. The
author's rig offers the same in one plug orientation (56 kOhm from 5 V to CC2), and Linux runs on the
iPad with only that, but the author has not tested a plain USB-A to USB-C cable.

### GPIO7, GPIO8, GPIO10 must stay unconnected

The exploit firmware tree used here (`usbliter8-t8027`, passthrough branch) always compiles the glue for
the author's rig (`USBLITER8_WRAPPER_VBUS=1` is set unconditionally in `CMakeLists.txt`, it is not a
cmake option). At power-up it drives **GPIO8 low**, sets **GPIO7 to input** and drives **GPIO10 high**
(on the author's rig: PD transmitter off, CC boost off, VBUS switch on). On a plain board these pins do
nothing as long as nothing is wired to them. Do not connect anything to GPIO7, GPIO8 or GPIO10. The
firmware does not need a VBUS switch: it never switches GPIO10 off again, so the iPad's power is simply
whatever the USB-A port provides.

## 1.3 Status LED

The WS2812 LED shows the exploit phase as in upstream usbliter8 (RGB board): blinking orange while the
board boots (about 2 s), steady orange idle/waiting, blue exploit running, green exploit succeeded,
red exploit failed. After the exploit the passthrough part itself keeps the LED as it is ("runs dark").
The authoritative signal is what the computer sees on USB (section 1.2). In stick mode
([08-stick.md](08-stick.md)) there are three more states: magenta AutoDFU, cyan blinking while the
images go out, green after `bootx`.

## 1.4 Wiring rules that still apply

- If the iPad shows up but USB transfers to it fail (no answer on EP0), check ground and connectors
  first; on the author's rig a loose GND wire cost four attempts.
- At least 4.75 V should reach the iPad under load; 4.5 V seen once on the author's rig was a too
  resistive VBUS path.
- USB2-only cables matter only later, for the iPad's own Linux USB host (SuperSpeed); not for the rig.

## 1.5 What is not documented

- A plain USB-A to USB-C cable from the RP2350-USB-A to the iPad: untested by the author.
- RP2350-USB-A USB-A port VBUS source and current limit: not documented by the author.
- Other RP2350 boards (upstream lists Waveshare RP2350 Zero, Pimoroni Tiny2350, Raspberry Pi Pico 2
  for the original exploit): the T8027 passthrough build was only built and run for
  `waveshare_rp2350_usb_a`.
