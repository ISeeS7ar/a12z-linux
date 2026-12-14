#!/usr/bin/env python3
"""Read the log of the stick/passthrough firmware over the board's USB-C port.

The firmware answers vendor request 0xc0/0x47 (wValue and wIndex 0x3838) on its
own status device (2e8a:4747) and on whatever device it passes through.
"""
import sys

import usb.core

for d in usb.core.find(find_all=True):
    if (d.idVendor, d.idProduct) == (0x2E8A, 0x4747) or d.idVendor in (0x05AC, 0x1D6B):
        try:
            data = d.ctrl_transfer(0xC0, 0x47, 0x3838, 0x3838, 4096, 2000)
        except Exception as exc:  # noqa: BLE001
            print(f"{d.idVendor:04x}:{d.idProduct:04x}: {exc!r}", file=sys.stderr)
            continue
        print(f"--- {d.idVendor:04x}:{d.idProduct:04x}")
        print(bytes(data).decode("utf-8", "replace"))
