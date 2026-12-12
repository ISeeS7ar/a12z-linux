#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Paul Praschl
# acmslow.py "<shell command>" [wait seconds]
# Run one shell command on the iPad's Linux USB console (CDC-ACM gadget) and
# print its output. Writes in 16-byte chunks with 30 ms pauses (the console
# drops faster input). The port is the first match of $ACM_GLOB
# (default /dev/cu.usbmodema12z_dwc2*, the name macOS gives the gadget).
import glob, os, sys, time
import serial
port = glob.glob(os.environ.get('ACM_GLOB', '/dev/cu.usbmodema12z_dwc2*'))[0]
s = serial.Serial(port, 115200, timeout=0.3)
def w(b):
    for i in range(0, len(b), 16):
        s.write(b[i:i+16]); s.flush(); time.sleep(0.03)
w(b'\x03\n'); time.sleep(0.5)
w(b'stty -echo 2>/dev/null; export PS1=\n'); time.sleep(0.8); s.read(65536)
cmd = sys.argv[1]; wait = float(sys.argv[2]) if len(sys.argv) > 2 else 5
w((cmd + '; echo __EN""D__\n').encode()); t = time.time(); out = b''
while time.time() - t < wait and b'__END__' not in out[-200:]:
    out += s.read(65536)
sys.stdout.write(out.decode(errors='replace'))
