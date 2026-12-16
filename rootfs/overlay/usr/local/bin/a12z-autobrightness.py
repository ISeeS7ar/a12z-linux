#!/usr/bin/python3
# A12Z iPad, Plasma: screen and keyboard brightness follow the ambient light
# sensor (Plasma has no such function; under GNOME the Adaptive Brightness
# extension does this). Runs in the user session.
#
# The light level picks one of a few overlapping ranges ("buckets"); a value
# is only written when the bucket changes, so a manual change stays until
# the light changes noticeably. The keyboard backlight goes off after some
# seconds without a key or touchpad event and in bright light.
import os, time
import evdev
from evdev import ecodes
from gi.repository import Gio, GLib

# (from lux, to lux, screen brightness 0..1, keyboard backlight 0..1)
BUCKETS = [
    (0, 20, 0.50, 1.0),
    (5, 200, 0.70, 0.7),
    (50, 650, 0.85, 0.4),
    (350, 2000, 1.00, 0.2),
    (1000, 100000, 1.00, 0.0),
]
KBD_IDLE = float(os.environ.get("A12Z_KBD_IDLE", "30"))
PM = "org.kde.Solid.PowerManagement"
SCREEN = ("/org/kde/Solid/PowerManagement/Actions/BrightnessControl", PM + ".Actions.BrightnessControl")
KBD = ("/org/kde/Solid/PowerManagement/Actions/KeyboardBrightnessControl",
       PM + ".Actions.KeyboardBrightnessControl")

session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
system = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
bucket = None
kbd_lit = None          # what we last asked for: fraction or 0
last_key = time.monotonic()
watched = {}

def pm(target, method, *args):
    params = GLib.Variant("(%s)" % ("i" * len(args)), args) if args else None
    try:
        r = session.call_sync(PM, target[0], target[1], method, params, None,
                              Gio.DBusCallFlags.NONE, 2000, None)
        return r.unpack()[0] if r and r.n_children() else None
    except GLib.Error:
        return None     # PowerDevil not there yet, or no keyboard backlight

def set_screen(frac):
    top = pm(SCREEN, "brightnessMax")
    if not top:
        return
    cur, goal = pm(SCREEN, "brightness"), max(1, round(frac * top))
    if cur is None or cur == goal:
        return
    for i in range(1, 11):          # short ramp
        pm(SCREEN, "setBrightnessSilent", round(cur + (goal - cur) * i / 10))
        time.sleep(0.03)

def set_kbd(frac):
    global kbd_lit
    if frac == kbd_lit:
        return
    top = pm(KBD, "keyboardBrightnessMax")
    if not top:
        return                      # no keyboard attached: ask again next time
    pm(KBD, "setKeyboardBrightnessSilent", round(frac * top))
    kbd_lit = frac
    print("keyboard backlight %d %%" % round(frac * 100), flush=True)

def kbd_update():
    if bucket is None:
        return
    idle = time.monotonic() - last_key > KBD_IDLE
    set_kbd(0 if idle else BUCKETS[bucket][3])

def light(lux):
    global bucket
    if bucket is not None and BUCKETS[bucket][0] <= lux <= BUCKETS[bucket][1]:
        return
    fits = [i for i, b in enumerate(BUCKETS) if b[0] <= lux <= b[1]]
    if not fits:
        return
    # of the ranges that fit, the one next to where we are
    new = min(fits, key=lambda i: abs(i - (bucket if bucket is not None else i)))
    if new == bucket:
        return
    bucket = new
    print("light %.0f lux: screen %d %%" % (lux, BUCKETS[bucket][2] * 100), flush=True)
    set_screen(BUCKETS[bucket][2])
    kbd_update()

def get_light():
    try:
        r = system.call_sync("net.hadess.SensorProxy", "/net/hadess/SensorProxy",
                             "org.freedesktop.DBus.Properties", "Get",
                             GLib.Variant("(ss)", ("net.hadess.SensorProxy", "LightLevel")), None,
                             Gio.DBusCallFlags.NONE, 2000, None)
        return float(r.unpack()[0])
    except GLib.Error:
        return None

def props_changed(conn, sender, path, iface, signal, params):
    props = params.unpack()[1]
    if "LightLevel" in props:
        light(float(props["LightLevel"]))

def on_input(fd, cond, dev):
    global last_key
    gone = bool(cond & (GLib.IO_HUP | GLib.IO_ERR | GLib.IO_NVAL))
    if not gone:
        try:
            for ev in dev.read():
                if ev.type in (ecodes.EV_KEY, ecodes.EV_ABS, ecodes.EV_REL):
                    last_key = time.monotonic()
        except BlockingIOError:
            pass
        except OSError:
            gone = True
    if gone:                        # unplugged: scan() finds the new device
        watched.pop(dev.path, None)
        try:
            dev.close()
        except OSError:
            pass
        return False
    if kbd_lit == 0:
        kbd_update()
    return True

def scan():
    # keyboards and touchpads of the Smart Connector or USB/Bluetooth; needs the "input" group
    for path in evdev.list_devices():
        if path in watched:
            continue
        try:
            dev = evdev.InputDevice(path)
        except OSError:
            continue
        keys = dev.capabilities().get(ecodes.EV_KEY, [])
        if ecodes.KEY_A in keys or ecodes.BTN_TOOL_FINGER in keys and "Smart Connector" in dev.name:
            watched[path] = dev
            print("watching", dev.name, flush=True)
            GLib.io_add_watch(dev.fd, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, on_input, dev)
        else:
            dev.close()

def tick():
    global kbd_lit
    scan()
    if pm(KBD, "keyboardBrightnessMax") is None:
        kbd_lit = None              # keyboard gone: set again when it is back
    lux = get_light()
    if lux is not None:
        light(lux)
    kbd_update()
    return True

system.signal_subscribe("net.hadess.SensorProxy", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        "/net/hadess/SensorProxy", None, Gio.DBusSignalFlags.NONE, props_changed)
try:
    system.call_sync("net.hadess.SensorProxy", "/net/hadess/SensorProxy", "net.hadess.SensorProxy",
                     "ClaimLight", None, None, Gio.DBusCallFlags.NONE, -1, None)
except GLib.Error as e:
    print("claim light:", e.message, flush=True)
tick()
GLib.timeout_add_seconds(5, tick)
GLib.MainLoop().run()
