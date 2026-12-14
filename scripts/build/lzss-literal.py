#!/usr/bin/env python3
"""Wrap a kernel in Apple's "complzss" container without compressing it.

iBoot wants an rkrn payload as complzss (plus the monitor stub behind it).
Real LZSS output looks random, so xz cannot shrink it further. This writes
the same container with literals only (one 0xff flag byte per 8 bytes), which
iBoot unpacks like any other and which xz packs almost as well as the raw
input. Usage: lzss-literal.py <kernel> <extra> <out>
"""
import struct
import sys
import zlib

kernel = open(sys.argv[1], "rb").read()
extra = open(sys.argv[2], "rb").read()
body = bytearray()
for i in range(0, len(kernel), 8):
    chunk = kernel[i:i + 8]
    body.append((1 << len(chunk)) - 1)
    body += chunk
head = b"complzss" + struct.pack(">IIII", zlib.adler32(kernel), len(kernel), len(body), 1)
head = head.ljust(0x180, b"\0")
open(sys.argv[3], "wb").write(head + bytes(body) + extra)
