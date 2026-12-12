#!/usr/bin/env python3
# J417: keep stereo the right way round when the iPad is turned.
# Each of the eight speaker amps takes its sample from one slot of the frame:
# slot 0 is the left channel, slot 1 the right. The cs35l91 kernel driver
# offers that as the mixer control "<amp> ASP RX Slot"; this follows
# iio-sensor-proxy's orientation and sets the controls.
# Speakers: cn pair at one short edge, fh pair at the other; "left"/"right"
# as in the ADT names, which fit the "left-up" portrait.
import subprocess, sys

CARD = "J417"
GROUPS = ("CN Left", "CN Right", "FH Left", "FH Right")
L, R = 0, 1
MAP = {                      # cn-left, cn-right, fh-left, fh-right
    "left-up":   (L, R, L, R),
    "right-up":  (R, L, R, L),
    "bottom-up": (L, L, R, R),
    "normal":    (R, R, L, L),
}
current = None
def apply(orientation):
    global current
    if orientation not in MAP or orientation == current: return
    for group, slot in zip(GROUPS, MAP[orientation]):
        for part in ("Tweeter", "Woofer"):
            # the stream has four channels, woofers left/right in slots 0/1, tweeters in 2/3
            r = subprocess.run(["amixer", "-q", "-c", CARD, "cset", "name=%s %s ASP RX Slot" % (group, part),
                                str(slot + (2 if part == "Tweeter" else 0))],
                               capture_output=True, text=True)
            if r.returncode:
                print("%s %s: %s" % (group, part, r.stderr.strip()), flush=True); return
    current = orientation
    print("orientation %s: slots %s" % (orientation, MAP[orientation]), flush=True)

def get():
    out = subprocess.run(["gdbus", "call", "--system", "--dest", "net.hadess.SensorProxy", "--object-path", "/net/hadess/SensorProxy",
                          "--method", "org.freedesktop.DBus.Properties.Get", "net.hadess.SensorProxy", "AccelerometerOrientation"],
                         capture_output=True, text=True).stdout
    return out.split("'")[1] if "'" in out else None

if len(sys.argv) > 1:                       # j417-rotate.py <orientation>: set once
    apply(sys.argv[1]); sys.exit(0)
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
def changed(conn, sender, path, iface, signal, params):
    props = params.unpack()[1]
    if "AccelerometerOrientation" in props: apply(props["AccelerometerOrientation"])
bus.signal_subscribe("net.hadess.SensorProxy", "org.freedesktop.DBus.Properties", "PropertiesChanged", "/net/hadess/SensorProxy", None, Gio.DBusSignalFlags.NONE, changed)
try: bus.call_sync("net.hadess.SensorProxy", "/net/hadess/SensorProxy", "net.hadess.SensorProxy", "ClaimAccelerometer", None, None, Gio.DBusCallFlags.NONE, -1, None)
except GLib.Error as e: print("claim:", e.message, flush=True)
def poll():
    # a missed signal, or a card that appeared late: look again now and then
    apply(get() or "")
    return True
apply(get() or "")
GLib.timeout_add_seconds(10, poll)
GLib.MainLoop().run()
