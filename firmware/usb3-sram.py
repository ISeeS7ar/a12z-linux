#!/usr/bin/env python3
# usb3-sram.py <com.apple.driver.AppleT8027TypeCPhy> <out.bin>
#
# Builds apple/t8027-usb3-sram.bin, the USB3 PHY SRAM patch the ausb driver
# needs for SuperSpeed on the A12Z, from the kext of the 24B156 kernelcache
# for iPad8,9..iPad8,12. Get the kext with
#   ipsw kernel extract <kernelcache> com.apple.driver.AppleT8027TypeCPhy
# File format, little endian: records of u16 offset, u16 count, then count
# u16 values for the 32 bit registers at offset, offset + 4, ...
import hashlib, struct, sys

KEXT_SHA256 = "cf796e7565173bd57dd8b9bb71c3ab59e74333228d70d4bdb286a482f34a592f"
OUT_SHA256 = "93b2e273ca80f58e4dbc1f5ead5f6573298e0c9e8e995d4c6ac439d81fdcb22f"
# 18 tables of {u32 offset, u32 width, u32 mask, u32 value}: 16 of 0x101 entries, then 0xe4 and 4
TABLES = [(0x400 * i, 0xfffffff00774e588 + 0x1010 * i, 0x101) for i in range(16)] + \
         [(0x4000, 0xfffffff00775e688, 0xe4), (0x5c00, 0xfffffff00775f4c8, 4)]

d = open(sys.argv[1], "rb").read()
if hashlib.sha256(d).hexdigest() != KEXT_SHA256:
    sys.exit("this is not the kext of build 24B156 the table addresses were found for")
segs, off = [], 32
for _ in range(struct.unpack_from("<I", d, 16)[0]):
    cmd, size = struct.unpack_from("<II", d, off)
    if cmd == 0x19:
        vm, _, fo, fsz = struct.unpack_from("<QQQQ", d, off + 24)
        segs.append((vm, fo, fsz))
    off += size

def table(va, n):
    for vm, fo, fsz in segs:
        if vm <= va < vm + fsz:
            return [struct.unpack_from("<IIII", d, fo + va - vm + 16 * i) for i in range(n)]
    sys.exit("table address outside the kext")

regs = {}
for base, va, n in TABLES:
    for o, width, mask, value in table(va, n):
        if o == 0xffffffff:
            continue
        if mask != 0xffff or value > 0xffff:
            sys.exit("unexpected table entry")
        regs[base + o] = value
out, addrs, i = b"", sorted(regs), 0
while i < len(addrs):
    j = i
    while j + 1 < len(addrs) and addrs[j + 1] == addrs[j] + 4:
        j += 1
    out += struct.pack("<HH", addrs[i], j - i + 1) + b"".join(struct.pack("<H", regs[a]) for a in addrs[i:j + 1])
    i = j + 1
if hashlib.sha256(out).hexdigest() != OUT_SHA256:
    sys.exit("result differs from the reference")
open(sys.argv[2], "wb").write(out)
print("%s: %d values" % (sys.argv[2], len(addrs)))
