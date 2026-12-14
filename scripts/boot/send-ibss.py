#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Paul Praschl
"""Wait for the pwned DFU device behind the RP2350 passthrough, upload the
patched iBSS and start it.

    send-ibss.py <iBSS.patched.raw> [--pwned-timeout 120]

The DFU part of the author's runner (a12z-autodfu tools/run448_linux_boot.py:
wait_pwned, read_status_log, dfu_boot) without the RP2350 flashing:

  * 05ac:1227 whose serial contains "PWND:[" = exploit worked. The passthrough
    may re-enumerate right after, so wait 4 s and look again.
  * 2e8a:4747 = the passthrough firmware's status device: the exploit failed.
    Its ring log is printed and the script exits with code 3.
  * Upload: DFU_DNLOAD (class OUT request 1) in 2048-byte chunks (the DFU
    descriptor's size; --chunk 192 if the upload stalls, germin8's size on
    T8020), a zero-length DNLOAD, then request 8 (jump to the
    upload) and request 6. Request 6 usually ends in a pipe error after the
    jump; that is expected. These two requests are part of the patched
    handler's boot sequence; they are not a DFU_CLR_STATUS/DFU_ABORT recovery
    attempt (never send those to a pwned DFU on their own, see
    docs/troubleshooting.md).

Exit codes: 0 uploaded and started, 2 no pwned DFU within the timeout,
3 exploit failed (status device), 4 USB error during the upload.
"""

import argparse
import sys
import time
from pathlib import Path

import usb.core
import usb.util

APPLE = 0x05AC
CHUNK = 2048


def log(msg: str) -> None:
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def find_dev(pid=None, vid=APPLE):
    for d in usb.core.find(find_all=True, idVendor=vid):
        if pid is None or d.idProduct == pid:
            return d
    return None


def read_status_log(dev) -> str:
    try:
        data = dev.ctrl_transfer(0xC0, 0x47, 0x3838, 0x3838, 4096, 2000)
        return bytes(data).decode("utf-8", "replace")
    except Exception as exc:  # noqa: BLE001
        return f"<log read failed: {exc!r}>"


def wait_pwned(timeout: float):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        st = find_dev(0x4747, 0x2E8A)
        if st is not None:
            return None, read_status_log(st)
        d = find_dev(0x1227)
        if d is not None:
            try:
                s = d.serial_number
            except Exception as exc:  # noqa: BLE001
                s = f"<{exc!r}>"
            if s and "PWND:[" in s:
                # print only the part before the ECID
                log(f"pwned DFU: {s.split(' ECID')[0]} ... PWND")
                usb.util.dispose_resources(d)
                time.sleep(4)
                d2 = find_dev(0x1227)
                if d2 is not None:
                    try:
                        if "PWND:[" in (d2.serial_number or ""):
                            return d2, None
                    except Exception as exc:  # noqa: BLE001
                        log(f"re-find error: {exc!r}")
                continue
            log("DFU device present but not pwned (yet)")
        time.sleep(1)
    return None, None


def dfu_boot(dev, image: bytes, chunk: int = CHUNK) -> None:
    t = time.monotonic()
    for off in range(0, len(image), chunk):
        dev.ctrl_transfer(0x21, 1, 0, 0, image[off:off + chunk], 5000)
    dev.ctrl_transfer(0x21, 1, 0, 0, None, 1000)
    log(f"iBSS uploaded: {len(image)} bytes, chunk {chunk}, "
        f"{time.monotonic() - t:.1f} s")
    for req in (8, 6):
        try:
            dev.ctrl_transfer(0x21, req, 0, 0, None, 1000)
            log(f"request {req}: ack")
        except usb.core.USBError as exc:
            log(f"request {req}: {exc!r} (expected for 6)")
            break
    usb.util.dispose_resources(dev)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("ibss", type=Path)
    ap.add_argument("--pwned-timeout", type=float, default=120)
    ap.add_argument("--chunk", type=int, default=CHUNK,
                    help="bytes per DFU_DNLOAD (default 2048, 192 if it stalls)")
    args = ap.parse_args()
    image = args.ibss.read_bytes()
    log(f"waiting up to {args.pwned_timeout:.0f} s for 05ac:1227 PWND or 2e8a:4747")
    dev, slog = wait_pwned(args.pwned_timeout)
    if dev is None:
        if slog:
            print(slog)
            log("status_device: exploit failed")
            return 3
        log("no pwned DFU device")
        return 2
    try:
        dfu_boot(dev, image, args.chunk)
    except usb.core.USBError as exc:
        log(f"USB error during the upload: {exc!r}")
        return 4
    return 0


if __name__ == "__main__":
    sys.exit(main())
