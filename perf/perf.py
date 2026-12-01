#!/usr/bin/env python3
"""Measure what window snapping costs: Hyprland + quickshell CPU, wake-ups, GPU
time, snap.lua ticks/nudges and custom events, for fixed scripted phases.

  perf.py <label> [phase ...]     phases: idle focus drag   (default: all)

Works on a throwaway window on a spare workspace made floating for the run.
Results are appended as JSON lines to results.jsonl next to this file.
"""
import glob
import importlib.machinery
import importlib.util
import json
import os
import socket
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
loader = importlib.machinery.SourceFileLoader("snaptest", os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "tests", "snap-test"))
spec = importlib.util.spec_from_loader("snaptest", loader)
st = importlib.util.module_from_spec(spec)
loader.exec_module(st)

SPARE = os.environ.get("SPARE", "9")   # the spare workspace to test on
HYPR = int(subprocess.check_output(["pgrep", "-x", "Hyprland"]).split()[0])
QS = int(subprocess.check_output(["pgrep", "-x", "quickshell"]).split()[0])
assert len(subprocess.check_output(["pgrep", "-x", "quickshell"]).split()) == 1
IDLE_SECONDS = float(os.environ.get("IDLE_SECONDS", "60"))


def proc_sample(pid):
    cpu = time.clock_gettime_ns(((~pid) << 3) | 2)   # the whole process, exited threads included
    vol = invol = 0
    main_vol = 0
    for t in glob.glob(f"/proc/{pid}/task/*"):
        try:
            with open(t + "/status") as f:
                for line in f:
                    if line.startswith("voluntary_ctxt_switches"):
                        n = int(line.split()[1])
                        vol += n
                        if t.endswith("/" + str(pid)):
                            main_vol = n
                    elif line.startswith("nonvoluntary_ctxt_switches"):
                        invol += int(line.split()[1])
        except OSError:
            pass
    gpu = {}
    for fd in glob.glob(f"/proc/{pid}/fdinfo/*"):
        try:
            with open(fd) as f:
                text = f.read()
        except OSError:
            continue
        if "drm-client-id" not in text:
            continue
        cid, ns = None, 0
        for line in text.splitlines():
            if line.startswith("drm-client-id"):
                cid = line.split()[1]
            elif line.startswith("drm-engine-render"):
                ns = int(line.split()[1])
        if cid is not None:
            gpu[cid] = max(gpu.get(cid, 0), ns)
    return dict(cpu=cpu, vol=vol, invol=invol, main=main_vol, gpu=sum(gpu.values()))


def forks():
    with open("/proc/stat") as f:
        for line in f:
            if line.startswith("processes"):
                return int(line.split()[1])
    return 0


class Events(threading.Thread):
    """Counts what Hyprland sends on its event socket (what the shell hears)."""

    def __init__(self):
        super().__init__(daemon=True)
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.connect(f"{st.RUN}/hypr/{st.SIG}/.socket2.sock")
        self.total = 0
        self.custom = 0
        self.start()

    def run(self):
        buf = b""
        while True:
            try:
                data = self.s.recv(65536)
            except OSError:
                return
            if not data:
                return
            buf += data
            *lines, buf = buf.split(b"\n")
            for line in lines:
                self.total += 1
                if line.startswith(b"custom>>window-snap"):
                    self.custom += 1


def snap_loaded():
    return "ticks=" in st.lua_value("window_snap and window_snap.stats()")


def snap_stats():
    if not snap_loaded():
        return dict(ticks=0, asks=0, state="off")
    return st.stats()


class Meter:
    def __init__(self, events):
        self.events = events

    def begin(self):
        self.c0 = st.cursor()
        self.s0 = snap_stats()
        time.sleep(0.05)
        self.t0 = time.monotonic()
        self.h0, self.q0 = proc_sample(HYPR), proc_sample(QS)
        self.e0 = (self.events.total, self.events.custom)
        self.f0 = forks()

    def end(self, label, phase):
        h1, q1 = proc_sample(HYPR), proc_sample(QS)
        seconds = time.monotonic() - self.t0
        f1 = forks()
        e1 = (self.events.total, self.events.custom)
        time.sleep(0.05)
        s1 = snap_stats()
        c1 = st.cursor()
        # every phase ends with the pointer where it began: if not, a real hand was on the mouse
        disturbed = abs(c1[0] - self.c0[0]) > 3 or abs(c1[1] - self.c0[1]) > 3
        if phase.startswith("focus"):
            disturbed = False
        if phase == "idle" and (e1[0] - self.e0[0]) > 0:
            disturbed = True
        row = dict(disturbed=disturbed,
            label=label, phase=phase, seconds=round(seconds, 2),
            hypr_cpu_ms=round((h1["cpu"] - self.h0["cpu"]) / 1e6, 2),
            hypr_wakes=h1["vol"] - self.h0["vol"],
            hypr_main_wakes=h1["main"] - self.h0["main"],
            hypr_gpu_ms=round((h1["gpu"] - self.h0["gpu"]) / 1e6, 2),
            qs_cpu_ms=round((q1["cpu"] - self.q0["cpu"]) / 1e6, 2),
            qs_wakes=q1["main"] - self.q0["main"],
            qs_gpu_ms=round((q1["gpu"] - self.q0["gpu"]) / 1e6, 2),
            ticks=s1["ticks"] - self.s0["ticks"], asks=s1["asks"] - self.s0["asks"],
            events=e1[0] - self.e0[0], custom=e1[1] - self.e0[1],
            forks=f1 - self.f0, state=s1["state"],
        )
        with open(os.path.join(HERE, "results.jsonl"), "a") as f:
            f.write(json.dumps(row) + "\n")
        print(f"  {phase:<26} {row['seconds']:5.1f}s  hypr cpu {row['hypr_cpu_ms']:7.1f} ms  wakes {row['hypr_main_wakes']:6d}"
              f"  gpu {row['hypr_gpu_ms']:7.1f} ms | qs cpu {row['qs_cpu_ms']:6.1f} ms  wakes {row['qs_wakes']:5d}  gpu {row['qs_gpu_ms']:6.1f} ms"
              f" | ticks {row['ticks']:4d} asks {row['asks']:4d} events {row['events']:4d} custom {row['custom']:3d} forks {row['forks']}"
              + ("   <-- DISTURBED (pointer moved by hand?)" if disturbed else ""),
              flush=True)
        return row


def second_window(live):
    """A second throwaway window, for the focus test."""
    for c in st.clients():
        if c["class"] == "snaptest2":
            return c["address"]
    st.lua('hl.exec_cmd("kitty --class snaptest2 --title \'snap test 2 (closes itself)\' -o confirm_os_window_close=0 sleep 900")')
    for _ in range(80):
        time.sleep(0.1)
        found = [c for c in st.clients() if c["class"] == "snaptest2"]
        if found:
            time.sleep(0.7)
            return found[0]["address"]
    raise RuntimeError("second window did not open")


def main():
    label = sys.argv[1]
    phases = sys.argv[2:] or ["idle", "focus", "drag"]
    before_ws = json.loads(st.hypr("j/activeworkspace"))["id"]
    live = st.Live()                      # remembers focus and pointer, puts them back in clean_up()
    live.wait_for_still_pointer()
    events = Events()
    meter = Meter(events)
    other = None
    print(f"[{label}] snap loaded: {snap_loaded()}", flush=True)
    try:
        st.lua(f'hl.dispatch(hl.dsp.focus({{ workspace = "{SPARE}" }}))')
        time.sleep(0.3)
        st.lua(f'o.workspace_mode({{ workspace = "{SPARE}", mode = "floating" }})')
        time.sleep(0.3)
        live.screen = st.Screen()         # read again now that titlebars are set up
        live.open_window()
        live.mouse = st.FakeMouse()
        if not live.titlebar:
            raise RuntimeError("test window has no titlebar")
        s = live.screen
        live.reset()

        if "idle" in phases:
            time.sleep(2.5)
            meter.begin()
            time.sleep(IDLE_SECONDS)
            meter.end(label, "idle")

        if "focus" in phases:
            other = second_window(live)
            sel = f'"address:{other}"'
            ox, oy = int(s.x + s.w * 0.75 - 300), int(s.y + s.h / 2 - 180)
            st.lua(f'hl.dispatch(hl.dsp.window.resize({{ x = 600, y = 400, relative = false, window = {sel} }})) '
                   f'hl.dispatch(hl.dsp.window.move({{ x = {ox}, y = {oy}, relative = false, window = {sel} }}))')
            live.reset(at=(int(s.x + s.w * 0.25 - 300), int(s.y + s.h / 2 - 180)))
            ax, ay = live.geometry()[0]
            spots = [(ax + 300, ay + 200), (ox + 300, oy + 200)]
            time.sleep(2.5)
            meter.begin()
            for i in range(16):                    # 16 click-to-focus changes, 2 s apart
                x, y = spots[i % 2]
                cx, cy = st.cursor()
                live.mouse.glide(x - cx, y - cy, 0.25)
                time.sleep(0.1)
                live.mouse.button(True)
                time.sleep(0.06)
                live.mouse.button(False)
                time.sleep(1.59)
            meter.end(label, "focus x16")
            st.lua(f'hl.dispatch(hl.dsp.window.close({{ window = {sel} }}))')
            other = None
            time.sleep(0.5)
            live.home = (int(s.x + s.w * 0.25 - 300), int(s.y + s.h / 2 - 180))

        if "drag" in phases:
            live.home = (int(s.x + s.w * 0.25 - 300), int(s.y + s.h / 2 - 180))
            live.reset()
            time.sleep(2.5)
            live.press_titlebar()
            live.mouse.glide(40, 30, 0.3)          # the drag is on
            time.sleep(0.3)

            meter.begin()
            for _ in range(2):                     # 10 s moving in the middle of the screen
                live.mouse.glide(300, 0, 1.25)
                live.mouse.glide(0, 150, 1.25)
                live.mouse.glide(-300, 0, 1.25)
                live.mouse.glide(0, -150, 1.25)
            meter.end(label, "drag: moving, middle")

            meter.begin()
            time.sleep(10)                         # button down, pointer still
            meter.end(label, "drag: held still, middle")

            live.mouse.glide_to(s.x + s.w - 3, s.y + s.h / 2, 0.5)
            time.sleep(0.6)
            up = st.preview_up()
            meter.begin()
            time.sleep(10)                         # still, in the right-edge zone: box up
            meter.end(label, f"drag: held still, box {'up' if up else 'NOT up'}")

            meter.begin()
            for _ in range(2):                     # 10 s sliding along the edge: box changes shape
                live.mouse.glide(0, -(s.h / 2 - 40), 1.25)
                live.mouse.glide(0, s.h / 2 - 40, 1.25)
                live.mouse.glide(0, s.h / 2 - 40, 1.25)
                live.mouse.glide(0, -(s.h / 2 - 40), 1.25)
            meter.end(label, "drag: along edge, box moves")

            meter.begin()
            for _ in range(5):                     # 10 s in and out of the zone: box shows and hides
                live.mouse.glide(-200, 0, 0.5)
                time.sleep(0.5)
                live.mouse.glide(200, 0, 0.5)
                time.sleep(0.5)
            meter.end(label, "drag: in/out of zone x5")

            time.sleep(0.3)
            want_at, want_size = s.window("right", True)
            meter.begin()
            ms = live.let_go(want_at, want_size) if snap_loaded() else live.let_go()
            time.sleep(1.0)
            row = meter.end(label, "drop + 1 s")
            print(f"  snapped {ms if ms is None else round(ms, 1)} ms after letting go", flush=True)
            time.sleep(1.5)
    finally:
        try:
            if other:
                st.lua(f'hl.dispatch(hl.dsp.window.close({{ window = "address:{other}" }}))')
        except Exception as e:
            print("  (clean-up problem:", e, ")")
        live.clean_up()
        time.sleep(0.3)
        # the spare workspace goes back to what it was, and Chris's workspace back on screen
        try:
            st.lua(f'o.workspace_mode({{ workspace = "{SPARE}", mode = "dwindle" }})')
            st.lua(f'hl.dispatch(hl.dsp.focus({{ workspace = "{before_ws}" }}))')
            if live.before_focus and st.client(live.before_focus):
                st.lua(f'hl.dispatch(hl.dsp.focus({{ window = "address:{live.before_focus}" }}))')
            st.lua(f"hl.dispatch(hl.dsp.cursor.move({{ x = {live.before_cursor[0]}, y = {live.before_cursor[1]} }}))")
        except Exception as e:
            print("  (clean-up problem:", e, ")")
    print(f"[{label}] done; workspace {json.loads(st.hypr('j/activeworkspace'))['id']}, focus {st.active_address()}", flush=True)


if __name__ == "__main__":
    main()
