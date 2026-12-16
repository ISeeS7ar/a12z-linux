#!/usr/bin/python3
# A12Z iPad: the side button blanks the screen (the display driver switches the
# backlight and the plane off with it) and wakes it again. GNOME itself only
# offers suspend or nothing for the power key, so its action is set to nothing
# and this does the toggle through org.gnome.ScreenSaver of the logged-in user.
# A tap on the dark screen wakes it too; GNOME swallows that touch.
# Under Plasma (kwin_wayland running) the screen is switched with
# kscreen-doctor --dpms instead; PowerDevil's power button action is "nothing".
import asyncio, glob, os, pwd, signal, subprocess, sys, time
import evdev
from evdev import ecodes

def session():
    for d in sorted(glob.glob("/run/user/*/bus")):
        uid = int(d.split("/")[3])
        if uid >= 1000:
            return uid, d
    return None, None

def saver(method, *args):
    uid, bus = session()
    if uid is None:
        return None
    env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS="unix:path=" + bus)
    cmd = ["setpriv", "--reuid", str(uid), "--regid", str(pwd.getpwuid(uid).pw_gid), "--clear-groups",
           "gdbus", "call", "--session", "--dest", "org.gnome.ScreenSaver",
           "--object-path", "/org/gnome/ScreenSaver",
           "--method", "org.gnome.ScreenSaver." + method, *args]
    try:
        return subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        return None

def kde():
    return subprocess.run(["pgrep", "-x", "kwin_wayland"], capture_output=True).returncode == 0

def dpms(state):
    uid, bus = session()
    if uid is None:
        return
    run = "/run/user/%d" % uid
    socks = sorted(os.path.basename(p) for p in glob.glob(run + "/wayland-*") if not p.endswith(".lock"))
    env = dict(os.environ, DBUS_SESSION_BUS_ADDRESS="unix:path=" + bus, XDG_RUNTIME_DIR=run,
               WAYLAND_DISPLAY=socks[0] if socks else "wayland-0", QT_QPA_PLATFORM="wayland")
    cmd = ["setpriv", "--reuid", str(uid), "--regid", str(pwd.getpwuid(uid).pw_gid), "--clear-groups",
           "kscreen-doctor", "--dpms", state]
    try:
        subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=5)
    except Exception:
        pass

def blank():
    if kde():
        dpms("off")
    else:
        saver("SetActive", "true")

def unblank():
    if kde():
        dpms("on")
    else:
        saver("SetActive", "false")

# GNOME does not count the power key as activity, and SetActive(false) alone
# leaves the monitor off, so waking is a key press from a device of our own.
wake_dev = evdev.UInput({ecodes.EV_KEY: [ecodes.KEY_UNKNOWN]}, name="a12z-wake")

def screen_off():
    for f in glob.glob("/sys/class/backlight/*/actual_brightness"):
        try:
            return int(open(f).read()) == 0
        except (OSError, ValueError):
            pass
    return saver("GetActive") == "(true,)"

async def wake():
    # Key first, then drop the shield: the other way round the monitor comes
    # on with the screen saver still active and GNOME blanks it again.
    wake_dev.write(ecodes.EV_KEY, ecodes.KEY_UNKNOWN, 1); wake_dev.syn()
    wake_dev.write(ecodes.EV_KEY, ecodes.KEY_UNKNOWN, 0); wake_dev.syn()
    await asyncio.sleep(0.4)
    unblank()

async def watch(dev):
    global last_blank
    was_active = False
    last = 0.0
    try:
        async for ev in dev.async_read_loop():
            if ev.type != ecodes.EV_KEY or ev.code != ecodes.KEY_POWER:
                continue
            if ev.value == 1:
                # The press itself wakes GNOME within a few 100 ms, so ask
                # the backlight, which is still off at this point, not GNOME.
                was_active = screen_off()
                print("press, screen was off:", was_active, flush=True)
                if was_active:
                    await wake()
            elif ev.value == 0 and not was_active and time.time() - last > 0.5:
                await asyncio.sleep(0.3)
                blank()
                print("blanked", flush=True)
                last = last_blank = time.time()
                asyncio.create_task(sleep_later(last_blank))
    except OSError:
        print("lost", dev.path, flush=True)
        sys.exit(1)  # systemd starts us again and the devices are looked up anew

last_blank = 0.0

# a few seconds after the button blanked the screen the system goes to
# sleep (s2idle), unless the screen was woken again meanwhile. The side button
# wakes it; the kernel swallows that press, so the sleep hook
# (/usr/lib/systemd/system-sleep/a12z) sends SIGUSR1 and the screen is woken here.
SLEEP_DELAY = float(os.environ.get("A12Z_SLEEP_DELAY", "3"))

async def sleep_later(stamp):
    await asyncio.sleep(SLEEP_DELAY)
    if stamp != last_blank or not screen_off() or os.path.exists("/run/a12z-nosleep"):
        return
    print("suspending", flush=True)
    subprocess.run(["systemctl", "suspend"], capture_output=True)


async def watch_touch(dev):
    # Touch down while the screen is dark: wake. Not within a second of
    # blanking, so the hand that pressed the button does not undo it.
    last_wake = 0.0
    try:
        async for ev in dev.async_read_loop():
            down = (ev.type == ecodes.EV_KEY and ev.code == ecodes.BTN_TOUCH and ev.value == 1) or \
                   (ev.type == ecodes.EV_ABS and ev.code == ecodes.ABS_MT_TRACKING_ID and ev.value >= 0)
            if not down:
                continue
            now = time.time()
            if now - last_wake < 1.0 or now - last_blank < 1.0 or not screen_off():
                continue
            last_wake = now
            print("tap, waking", flush=True)
            await wake()
    except OSError:
        print("lost", dev.path, flush=True)
        sys.exit(1)  # systemd starts us again and the devices are looked up anew

async def resumed():
    global last_blank
    print("resumed, waking the screen", flush=True)
    last_blank = 0.0
    await asyncio.sleep(0.3)
    await wake()

async def main():
    tasks = []
    for path in evdev.list_devices():
        dev = evdev.InputDevice(path)
        if dev.name == "a12z-wake":
            continue
        if ecodes.KEY_POWER in dev.capabilities().get(ecodes.EV_KEY, []):
            print("watching", dev.path, dev.name, flush=True)
            tasks.append(asyncio.create_task(watch(dev)))
        elif ecodes.ABS_MT_POSITION_X in [c for c, _ in dev.capabilities().get(ecodes.EV_ABS, [])]:
            print("tap to wake on", dev.path, dev.name, flush=True)
            tasks.append(asyncio.create_task(watch_touch(dev)))
    if not tasks:
        raise SystemExit("no power key device")
    asyncio.get_running_loop().add_signal_handler(signal.SIGUSR1, lambda: asyncio.create_task(resumed()))
    await asyncio.gather(*tasks)

asyncio.run(main())
