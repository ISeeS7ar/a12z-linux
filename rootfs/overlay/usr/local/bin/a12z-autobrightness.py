#!/usr/bin/python3
# A12Z iPad, Plasma: screen and keyboard brightness follow the ambient light
# sensor (Plasma has no such function; under GNOME the Adaptive Brightness
# extension does this). Runs in the user session.
#
# Screen: a curve of (lux, brightness) points, interpolated over log(lux).
# The curve is yours: when you move the brightness slider, the new value is
# stored as your point for the current light and the regulation goes on from
# there (as phones do). Only your own points are stored
# (~/.config/a12z-autobrightness.json; delete the file to start over). The
# curve in use is built from them and the default points: a default point
# gives way where it contradicts yours, an older point of yours is dropped
# where it contradicts a newer one.
#
# The backlight scale of this panel is steep at the top: the last quarter of
# the slider takes about three times the power of everything below it. The
# default curve therefore reaches the maximum only in very bright light.
#
# Keyboard backlight: by light level, off after some seconds without a key
# or touchpad event and in bright light.
import json, math, os, time
import evdev
from evdev import ecodes
from gi.repository import Gio, GLib

# default curve: (lux, screen brightness 0..1)
DEFAULT = [(0, 0.40), (10, 0.50), (50, 0.62), (200, 0.72), (650, 0.82), (2000, 0.92), (10000, 1.00)]
# (from lux, to lux, keyboard backlight 0..1), overlapping
KBD_BUCKETS = [(0, 20, 1.0), (5, 200, 0.7), (50, 650, 0.4), (350, 2000, 0.2), (1000, 100000, 0.0)]
KBD_IDLE = float(os.environ.get("A12Z_KBD_IDLE", "30"))
STEP = 0.03             # do not move for less than this (fraction of the range)
SETTLE = 4              # seconds the light has to ask for a change before it happens
NEAR = 0.35             # a learned point replaces the points within this many decades of lux
FLOOR = 0.02            # never darker than this by itself
KEEP = 12               # at most this many learned points
STORE = os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")),
                     "a12z-autobrightness.json")
PM = "org.kde.Solid.PowerManagement"
SCREEN = ("/org/kde/Solid/PowerManagement/Actions/BrightnessControl", PM + ".Actions.BrightnessControl")
KBD = ("/org/kde/Solid/PowerManagement/Actions/KeyboardBrightnessControl",
       PM + ".Actions.KeyboardBrightnessControl")

session = Gio.bus_get_sync(Gio.BusType.SESSION, None)
system = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
learned = []            # the user's points (lux, brightness), oldest first
curve = list(DEFAULT)   # built from learned and DEFAULT
lux_now = None          # smoothed light level
lux_raw = None          # last reading
readings = 0            # light readings since the start
pending = None          # a foreign brightness value seen once, learned when seen twice
last_set = None         # raw value we last wrote, None until the first write
want_since = None       # since when the light asks for another value
kbd_bucket = None
kbd_lit = None          # what we last asked for: fraction or 0
last_key = time.monotonic()
watched = {}


def x(lux):
    return math.log10(max(lux, 0.0) + 1.0)


def build():
    """The curve in use: the user's points, and the default points that fit them."""
    global curve, learned
    kept = []
    for l, b in reversed(learned):          # newest first: an older point that contradicts is dropped
        if all((l - kl) * (b - kb) >= 0 for kl, kb in kept):
            kept.append((l, b))
    learned = list(reversed(kept))
    pts = list(learned)
    for l, b in DEFAULT:
        if any(abs(x(l) - x(kl)) <= NEAR for kl, _ in learned):
            continue
        lo = max([kb for kl, kb in learned if kl < l], default=0.0)
        hi = min([kb for kl, kb in learned if kl > l], default=1.0)
        pts.append((l, min(max(b, lo), hi)))
    curve = sorted(pts)


def load():
    global learned
    try:
        pts = [(float(l), float(b)) for l, b in json.load(open(STORE))["learned"]]
        if all(0 <= b <= 1 and l >= 0 for l, b in pts):
            learned = pts[-KEEP:]
            print("%d learned points from %s" % (len(learned), STORE), flush=True)
    except (OSError, ValueError, KeyError, TypeError):
        pass
    build()


def save():
    try:
        os.makedirs(os.path.dirname(STORE), exist_ok=True)
        with open(STORE + ".tmp", "w") as f:
            json.dump({"learned": [[round(l, 1), round(b, 3)] for l, b in learned]}, f)
        os.replace(STORE + ".tmp", STORE)
    except OSError as e:
        print("cannot store the curve:", e, flush=True)


def target(lux):
    """Brightness the curve gives for this light, 0..1."""
    v = x(lux)
    if v <= x(curve[0][0]):
        return curve[0][1]
    for (l0, b0), (l1, b1) in zip(curve, curve[1:]):
        if v <= x(l1):
            return b0 + (b1 - b0) * (v - x(l0)) / max(x(l1) - x(l0), 1e-6)
    return curve[-1][1]


def learn(lux, frac):
    """The user chose frac at this light: remember it and rebuild the curve."""
    global learned
    learned = [(l, b) for l, b in learned if abs(x(l) - x(lux)) > NEAR][-(KEEP - 1):] + [(lux, frac)]
    build()
    save()
    print("learned: %.0f lux -> %d %%; curve %s" % (
        lux, round(frac * 100), " ".join("%.0f:%d" % (l, round(b * 100)) for l, b in curve)), flush=True)


def pm(tgt, method, *args):
    params = GLib.Variant("(%s)" % ("i" * len(args)), args) if args else None
    try:
        r = session.call_sync(PM, tgt[0], tgt[1], method, params, None,
                              Gio.DBusCallFlags.NONE, 2000, None)
        return r.unpack()[0] if r and r.n_children() else None
    except GLib.Error:
        return None     # PowerDevil not there yet, or no keyboard backlight


def ramp(cur, goal):
    global last_set
    for i in range(1, 11):
        last_set = round(cur + (goal - cur) * i / 10)
        pm(SCREEN, "setBrightnessSilent", last_set)
        time.sleep(0.03)
    got = pm(SCREEN, "brightness")      # what is really set (a failed write is not a manual change)
    if got is not None:
        last_set = got


def screen():
    """Every two seconds: notice a manual change, else follow the light."""
    global last_set, want_since, pending
    top, cur = pm(SCREEN, "brightnessMax"), pm(SCREEN, "brightness")
    if not top or cur is None or lux_now is None:
        return
    if last_set is not None and abs(cur - last_set) > max(1, top // 200):
        # somebody else moved it. Learn it once it stands still (not in the middle of a drag) and
        # the light is known and steady (not on the way into another room).
        steady = readings >= 3 and abs(x(lux_raw) - x(lux_now)) < 0.3
        if pending == cur and steady:
            learn(lux_now, cur / top)
            last_set, want_since, pending = cur, None, None
        else:
            pending = cur
        return
    pending = None
    goal = max(round(FLOOR * top), round(target(lux_now) * top))
    if last_set is not None and abs(goal - cur) < STEP * top:
        want_since = None
        return
    now = time.monotonic()
    if last_set is not None and want_since is None:
        want_since = now
        return
    if last_set is not None and now - want_since < SETTLE:
        return
    print("light %.0f lux: screen %d %%" % (lux_now, round(goal * 100 / top)), flush=True)
    ramp(cur, goal)
    want_since = None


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
    global kbd_bucket
    if lux_now is None:
        return
    b = kbd_bucket
    if b is None or not KBD_BUCKETS[b][0] <= lux_now <= KBD_BUCKETS[b][1]:
        fits = [i for i, k in enumerate(KBD_BUCKETS) if k[0] <= lux_now <= k[1]]
        if fits:    # of the ranges that fit, the one next to where we are
            kbd_bucket = min(fits, key=lambda i: abs(i - (b if b is not None else i)))
    if kbd_bucket is None:
        return
    idle = time.monotonic() - last_key > KBD_IDLE
    set_kbd(0 if idle else KBD_BUCKETS[kbd_bucket][2])


def light(lux):
    global lux_now, lux_raw, readings
    lux_raw, readings = lux, readings + 1
    # smoothed over a few readings, in log space (a hand over the sensor is no dusk)
    lux_now = lux if lux_now is None else 10 ** (0.6 * x(lux_now) + 0.4 * x(lux)) - 1


def get_light():
    try:
        r = system.call_sync("net.hadess.SensorProxy", "/net/hadess/SensorProxy",
                             "org.freedesktop.DBus.Properties", "Get",
                             GLib.Variant("(ss)", ("net.hadess.SensorProxy", "LightLevel")), None,
                             Gio.DBusCallFlags.NONE, 2000, None)
        return float(r.unpack()[0])
    except GLib.Error:
        return None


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


def claim():
    try:        # harmless to repeat; needed again when iio-sensor-proxy has restarted
        system.call_sync("net.hadess.SensorProxy", "/net/hadess/SensorProxy", "net.hadess.SensorProxy",
                         "ClaimLight", None, None, Gio.DBusCallFlags.NONE, 2000, None)
    except GLib.Error as e:
        print("claim light:", e.message, flush=True)


def poll():
    lux = get_light()
    if lux is not None:
        light(lux)
    screen()
    return True


def tick():
    global kbd_lit
    scan()
    if pm(KBD, "keyboardBrightnessMax") is None:
        kbd_lit = None              # keyboard gone: set again when it is back
    kbd_update()
    return True


load()
claim()
poll()
tick()
GLib.timeout_add_seconds(2, poll)
GLib.timeout_add_seconds(5, tick)
GLib.timeout_add_seconds(60, lambda: claim() or True)
GLib.MainLoop().run()
