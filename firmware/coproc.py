#!/usr/bin/env python3
"""coproc.py - turn the extracted GPU/SIO firmware payloads into the files the kernel loads.

  coproc.py gpu <armfw_g11g payload (rkosftab)> <out agx-g11g-20G81.bin>
  coproc.py sio <SmartIOFirmware_ASCv2 payload> <out sio-t8027.bin>

The payloads are what `ipsw img4 im4p extract` gives. The GPU one is an
"rkosftab" container with one Mach-O; this cuts it out. The SIO one already is
a Mach-O; this only checks it. The kernel (agx, apple-sio) loads the results
from /lib/firmware/apple/ itself, so they need no APTicket.
"""
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF


def macho_check(blob, what):
    if len(blob) < 32 or struct.unpack_from("<I", blob)[0] != MH_MAGIC_64:
        sys.exit(f"{what}: not a 64 bit Mach-O")


def gpu(src):
    off = src.find(b"rkosftab")
    if off < 0:
        sys.exit("gpu: no rkosftab header")
    count = struct.unpack_from("<I", src, off + 8)[0]
    for i in range(count):
        tag, foff, size = struct.unpack_from("<4sII", src, off + 16 + 16 * i)
        blob = src[foff:foff + size]
        if len(blob) == size and blob[:4] == struct.pack("<I", MH_MAGIC_64):
            return blob
    sys.exit("gpu: no Mach-O entry in the rkosftab")


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in ("gpu", "sio"):
        sys.exit(__doc__)
    src = open(sys.argv[2], "rb").read()
    out = gpu(src) if sys.argv[1] == "gpu" else src
    macho_check(out, sys.argv[1])
    open(sys.argv[3], "wb").write(out)
    print(f"{sys.argv[3]}: {len(out)} bytes")


if __name__ == "__main__":
    main()
