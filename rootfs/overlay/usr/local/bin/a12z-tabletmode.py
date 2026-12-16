#!/usr/bin/python3
# A12Z iPad: tablet mode follows the keyboards. A switch device of our own
# reports SW_TABLET_MODE = 1 while no physical keyboard is attached (USB,
# Bluetooth or Smart Connector) and 0 while there is one. libinput hands the
# switch to the desktop: KWin (Plasma) and GNOME use it for their tablet
# mode, the on-screen keyboard and automatic rotation.
import os, time
import evdev
from evdev import ecodes

NAME = "A12Z tablet mode switch"
BUSES = (0x03, 0x05)                    # BUS_USB, BUS_BLUETOOTH
LETTERS = {ecodes.KEY_A, ecodes.KEY_Z, ecodes.KEY_Q, ecodes.KEY_ENTER, ecodes.KEY_SPACE}

def is_keyboard(path):
    try:
        dev = evdev.InputDevice(path)
    except OSError:
        return False
    try:
        keys = set(dev.capabilities().get(ecodes.EV_KEY, []))
        if not LETTERS <= keys:
            return False                # buttons, remote controls, our own devices
        real = os.path.realpath("/sys/class/input/%s/device" % os.path.basename(path))
        if "/virtual/" in real:
            return False                # uinput: key injectors, on-screen keyboards
        return dev.info.bustype in BUSES or dev.name.startswith("Apple Smart Connector")
    finally:
        dev.close()

def main():
    ui = evdev.UInput({ecodes.EV_SW: [ecodes.SW_TABLET_MODE]}, name=NAME)
    state, seen = None, None
    while True:
        now = sorted(evdev.list_devices())
        if now != seen:
            seen = now
            tablet = 0 if any(is_keyboard(p) for p in now) else 1
            if tablet != state:
                state = tablet
                ui.write(ecodes.EV_SW, ecodes.SW_TABLET_MODE, tablet)
                ui.syn()
                print("tablet mode", "on" if tablet else "off", flush=True)
        time.sleep(1)

main()
