#!/usr/bin/python3
# a12z-gpu-thermal.py: thermal guard for the GPU's top performance states.
# The AGX firmware's own thermal limits are pinned by the driver, so nothing else slows the
# GPU down when the die gets hot. This reads the SoC die sensors (apple-soc-temp hwmon) once
# a second and sets /sys/module/agx/parameters/max_pstate: 6 (1098 MHz) while cool, 4 (740 MHz,
# about half the power) when warm, 2 (456 MHz) when hot. Limits in degrees C: --warm, --hot;
# a level is left again only HYST degrees below its limit. --log prints one line per second.
import argparse, glob, os, sys, time
P = "/sys/module/agx/parameters/max_pstate"
HYST = 8
ap = argparse.ArgumentParser()
ap.add_argument("--warm", type=float, default=80.0)
ap.add_argument("--hot", type=float, default=92.0)
ap.add_argument("--top", type=int, default=6)
ap.add_argument("--log", action="store_true")
a = ap.parse_args()

def sensors():
    out = []
    for h in glob.glob("/sys/class/hwmon/hwmon*"):
        try: name = open(h + "/name").read().strip()
        except OSError: continue
        if "temp" not in name and "soc" not in name: continue
        out += glob.glob(h + "/temp*_input")
    return out

def read_max(files):
    best = None
    for f in files:
        try: v = int(open(f).read()) / 1000.0
        except (OSError, ValueError): continue
        if -20 < v < 150 and (best is None or v > best): best = v
    return best

def set_pstate(n):
    try: open(P, "w").write(str(n))
    except OSError as e: print("cannot set max_pstate:", e, file=sys.stderr)

files = sensors()
if not files or not os.path.exists(P):
    sys.exit("no die temperature sensors or no agx driver")
level = 1          # 0 cool, 1 warm, 2 hot; start careful
set_pstate(4)
while True:
    t = read_max(files)
    new = level
    if t is None or t >= a.hot: new = 2          # no reading: stay slow
    elif level == 2 and t < a.hot - HYST: new = 1
    elif level == 1 and t < a.warm - HYST: new = 0
    elif level == 0 and t >= a.warm: new = 1
    if new != level:
        level = new
        set_pstate((a.top, 4, 2)[level])
        print("die %.1f C -> max_pstate %d" % (t if t is not None else -1, (a.top, 4, 2)[level]), flush=True)
    elif a.log:
        print("die %.1f C, max_pstate %d" % (t if t is not None else -1, (a.top, 4, 2)[level]), flush=True)
    time.sleep(1)
