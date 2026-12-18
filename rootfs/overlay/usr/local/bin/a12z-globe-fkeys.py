#!/usr/bin/python3
# a12z-globe-fkeys: Globe + top row gives F1..F12 on the Smart Connector keyboard.
#
# The keyboard has no F keys and no Fn layer of its own (RUN551): the top row
# sends the same consumer keys with or without Globe, and Globe is an ordinary
# key (KEY_KBD_LAYOUT_NEXT) that can be held. Globe and the top row come from
# the same input device; the letters, modifiers and arrows come from another
# one, which this leaves alone.
#
# This grabs the device with Globe and passes its events on through a uinput
# device. While Globe is held, the 12 top row keys become F1..F12. Globe alone
# still sends KEY_KBD_LAYOUT_NEXT, on release, when no top row key was used.
# Modifiers on the other device combine as usual (Alt+Globe+F4 = Alt+F4).
# If this stops, the grab goes with it and the keyboard works as before.
import sys, time
import evdev
from evdev import ecodes as e

GLOBE = e.KEY_KBD_LAYOUT_NEXT
ROW = [e.KEY_BRIGHTNESSDOWN, e.KEY_BRIGHTNESSUP, e.KEY_KEYBOARD, e.KEY_SEARCH,
       e.KEY_KBDILLUMDOWN, e.KEY_KBDILLUMUP, e.KEY_PREVIOUSSONG, e.KEY_PLAYPAUSE,
       e.KEY_NEXTSONG, e.KEY_MUTE, e.KEY_VOLUMEDOWN, e.KEY_VOLUMEUP]
FKEY = dict(zip(ROW, [e.KEY_F1, e.KEY_F2, e.KEY_F3, e.KEY_F4, e.KEY_F5, e.KEY_F6,
                      e.KEY_F7, e.KEY_F8, e.KEY_F9, e.KEY_F10, e.KEY_F11, e.KEY_F12]))
OUT_NAME = 'A12Z Globe F keys'
RESCAN = 0.5	# the keyboard comes back as a new device after every resume


def find(match):
    for p in evdev.list_devices():
        try:
            d = evdev.InputDevice(p)
        except OSError:
            continue
        if d.name.startswith('A12Z Globe'):
            d.close()
            continue
        keys = d.capabilities().get(e.EV_KEY, [])
        if match(d) and GLOBE in keys and e.KEY_BRIGHTNESSDOWN in keys:
            return d
        d.close()
    return None


def run(match=lambda d: d.name.startswith('Apple Smart Connector'), out_name=OUT_NAME, once=False):
    out = None
    while True:
        src = find(match)
        if src is None:
            if once:
                return
            time.sleep(RESCAN)
            continue
        caps = src.capabilities().get(e.EV_KEY, [])
        if out is None:
            # one output device for the life of the service: a keyboard that
            # comes and goes does not make the desktop see new devices
            keys = set(caps) | set(FKEY.values())
            out = evdev.UInput({e.EV_KEY: sorted(keys)}, name=out_name)
        try:
            src.grab()
        except OSError:
            src.close()
            time.sleep(RESCAN)
            continue
        print('using', src.path, src.name, flush=True)
        held = used = False
        down = {}		# source key -> key sent for it
        try:
            for ev in src.read_loop():
                if ev.type == e.EV_SYN:
                    out.syn()
                    continue
                if ev.type != e.EV_KEY:
                    continue		# scan codes would not match the keys we send
                code, val = ev.code, ev.value
                if code == GLOBE:
                    if val == 1:
                        held, used = True, False
                    elif val == 0:
                        if held and not used:
                            out.write(e.EV_KEY, GLOBE, 1)
                            out.syn()
                            out.write(e.EV_KEY, GLOBE, 0)
                        held = False
                    continue
                if val == 1:
                    k = FKEY[code] if held and code in FKEY else code
                    used = used or held	# Globe was part of a combination
                    down[code] = k
                    out.write(e.EV_KEY, k, 1)
                elif val == 0:
                    out.write(e.EV_KEY, down.pop(code, code), 0)
                else:
                    out.write(e.EV_KEY, down.get(code, code), val)
        except OSError:
            pass		# keyboard gone (detached, suspend)
        for k in down.values():
            out.write(e.EV_KEY, k, 0)
        out.syn()
        try:
            src.close()
        except OSError:
            pass
        if once:
            out.close()
            return
        time.sleep(RESCAN)


if __name__ == '__main__':
    run()
