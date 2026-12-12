#!/usr/bin/python3
# a12z-input-boost: during input, raise the CPU clock only when frames come late.
#
# schedutil leaves a busy UI thread at a middle clock (GNOME Maps dragged at
# 45 fps, 73 with the clock up). Holding both clusters at the top clock for
# every touch cost about 0.5 W where it brought nothing: Chrome scrolls at
# 119 fps either way. So this watches what reaches the screen. The
# kernel traces every page flip with its vblank number
# (drm:drm_vblank_event_delivered, read from a trace instance of its own):
# two flips more than one vblank apart are a late frame.
#
# While touch, pen, pointer or keyboard events arrive and for HOLD seconds
# after:
#  - LATE late frames within WINDOW raise the lowest allowed clock of every
#    cluster that has a core busier than BUSY to its top regular clock. The
#    bar is low because a thread that waits for the GPU between frames looks
#    idle at any clock (Maps: under 50 %); a cluster that does nothing at all
#    is left alone.
#  - After CALM seconds of frames on time a raised cluster goes one clock step
#    down. If frames come late again within CALM, it goes back up and stays
#    for LEARN seconds.
#  - No flips for IDLE seconds, or the end of input, drop everything.
# A 60 fps animation under the finger counts as late on the 120 Hz panel and is
# raised too, as long as a core is busy.
#
# Without input the same applies to an animation that tries for the panel rate
# and misses it (RUN515: MotionMark Leaves, 115 of 536 frames late at a middle
# clock, 2 of 754 at the top one): late frames count only while frames on time
# arrive in the same window. A video at a steady 24, 30 or 60 fps has no frame
# one vblank after the other and is left alone.
import glob, os, re, select, time
import evdev

HOLD = 1.0
WINDOW = 0.15
LATE = 3
ONTIME = 2	# frames on time in WINDOW that make late ones count without input
ANIMTICK = 0.04
BUSY = 0.15
CALM = 0.4
LEARN = 3.0
IDLE = 0.3
MAXGAP = 6	# vblanks; a longer gap is a pause, not a late frame
TICK = 0.05
POL = sorted(glob.glob('/sys/devices/system/cpu/cpufreq/policy*'))
INST = '/sys/kernel/tracing/instances/a12z-boost'
SEQ = re.compile(rb'seq=(\d+)')

def rd(p):
    with open(p) as f:
        return f.read().split()

class Cluster:
    def __init__(self, pol):
        self.pol = pol
        self.cpus = [int(c) for c in rd(pol + '/related_cpus')]
        # the clocks above scaling_max_freq are turbo states, leave them out
        top = int(rd(pol + '/scaling_max_freq')[0])
        self.steps = sorted(int(f) for f in rd(pol + '/scaling_available_frequencies') if int(f) <= top)
        self.level = 0
        self.write()

    def write(self):
        try:
            with open(self.pol + '/scaling_min_freq', 'w') as f:
                f.write(str(self.steps[self.level]))
        except OSError:
            pass

    def set(self, level):
        level = max(0, min(level, len(self.steps) - 1))
        if level != self.level:
            self.level = level
            self.write()

def busy():
    # per CPU: (busy jiffies, all jiffies)
    out = {}
    with open('/proc/stat') as f:
        for line in f:
            if line.startswith('cpu') and line[3].isdigit():
                p = line.split()
                v = [int(x) for x in p[1:9]]
                out[int(p[0][3:])] = (sum(v) - v[3] - v[4], sum(v))
    return out

def flips():
    """The page flip trace as a non-blocking fd, or None without tracing."""
    try:
        os.makedirs(INST, exist_ok=True)
        with open(INST + '/events/drm/drm_vblank_event_delivered/enable', 'w') as f:
            f.write('1')
        with open(INST + '/tracing_on', 'w') as f:
            f.write('1')
        return os.open(INST + '/trace_pipe', os.O_RDONLY | os.O_NONBLOCK)
    except OSError:
        return None

def main():
    cl = [Cluster(p) for p in POL]
    pipe = flips()
    devs, scanned, until, active = {}, 0, 0, False
    last = tick = seq = None
    late, lastflip, calm, learn, dropped = [], 0, 0, 0, 0
    ontime, inp_until = [], 0
    while True:
        now = time.monotonic()
        if now - scanned > 5:
            scanned = now
            for p in evdev.list_devices():
                if p not in devs:
                    try:
                        devs[p] = evdev.InputDevice(p)
                    except OSError:
                        pass
        fds = list(devs.values()) + ([pipe] if pipe is not None else [])
        r, _, _ = select.select(fds, [], [], TICK if active else 5)
        hit = False
        flow = pipe is not None and any(d is pipe for d in r)
        for d in r:
            if d is pipe:
                continue
            try:
                for ev in d.read():
                    if ev.type in (evdev.ecodes.EV_ABS, evdev.ecodes.EV_REL, evdev.ecodes.EV_KEY):
                        hit = True
            except OSError:
                devs.pop(d.path, None)
        now = time.monotonic()
        if hit:
            inp_until = now + HOLD
        if hit or flow:
            until = now + HOLD
            if not active:
                active, last, tick, seq, late, lastflip, calm = True, busy(), now, None, [], now, now
                ontime = []
        if not active:
            continue
        if now >= until:
            active = False
            for c in cl:
                c.set(0)
            continue
        if pipe is None:
            # no trace: the old behaviour, everything up while there is input
            for c in cl:
                c.set(len(c.steps))
            continue
        try:
            data = os.read(pipe, 65536)
        except OSError:
            data = b''
        for m in SEQ.finditer(data):
            s = int(m.group(1))
            if seq is not None and 1 < s - seq <= MAXGAP:
                late.append(now)
            elif seq is not None and s - seq == 1:
                ontime.append(now)
            seq, lastflip = s, now
        late = [t for t in late if now - t <= WINDOW]
        ontime = [t for t in ontime if now - t <= WINDOW]
        if now - tick >= TICK:
            cur = busy()
            hot = []
            for c in cl:
                top = 0.0
                for n in c.cpus:
                    if n in cur and n in last and cur[n][1] > last[n][1]:
                        top = max(top, (cur[n][0] - last[n][0]) / (cur[n][1] - last[n][1]))
                hot.append(top > BUSY)
            last, tick = cur, now
        else:
            hot = None
        if now - lastflip > IDLE:
            for c in cl:
                c.set(0)
            calm = now
        elif len(late) >= LATE and (now < inp_until or len(ontime) >= ONTIME):
            if hot is not None:
                if now - dropped < CALM:
                    learn = now + LEARN	# the step down was one too many
                for c, h in zip(cl, hot):
                    if h:
                        c.set(len(c.steps))
                late, calm = [], now
        elif now - calm >= CALM and now >= learn and not (late and (now < inp_until or ontime)):
            # without input a steady slow cadence (no frame on time) does not hold the clock
            for c in cl:
                if c.level:
                    c.set(c.level - 1)
                    dropped = now
            calm = now
        if hit and not data:
            # input events arrive faster than flips; do not spin on them
            time.sleep(0.004)
        elif not hit and now >= inp_until:
            # an animation without input: read the flips in batches
            time.sleep(ANIMTICK)

main()
