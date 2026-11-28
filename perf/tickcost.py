#!/usr/bin/env python3
"""What does a bare 40 ms Lua timer tick cost Hyprland? (snap.lua's watch/follow tick, minus side effects)"""
import importlib.machinery, importlib.util, os, sys, time, subprocess
loader = importlib.machinery.SourceFileLoader("snaptest", os.path.expanduser("~/.local/bin/snap-test"))
spec = importlib.util.spec_from_loader("snaptest", loader); st = importlib.util.module_from_spec(spec); loader.exec_module(st)
HYPR = int(subprocess.check_output(["pgrep", "-x", "Hyprland"]).split()[0])
def cpu(): return time.clock_gettime_ns(((~HYPR) << 3) | 2)
def wakes():
    for line in open(f"/proc/{HYPR}/task/{HYPR}/status"):
        if line.startswith("voluntary_ctxt_switches"): return int(line.split()[1])
SECONDS = 10
addr = st.clients()[0]["address"]
def measure(label):
    c0 = st.cursor(); time.sleep(0.1)
    a, w, t = cpu(), wakes(), time.monotonic(); time.sleep(SECONDS)
    b, w2, dt = cpu(), wakes(), time.monotonic() - t
    time.sleep(0.1); moved = st.cursor() != c0
    print(f"{label:<34} {(b-a)/1e6/dt:6.2f} ms cpu per s   {(w2-w)/dt:6.1f} wakes per s" + ("   <-- pointer moved by hand" if moved else ""), flush=True)
    return (b-a)/1e6/dt
for rep in range(4):
    base = measure("idle, no timer")
    st.lua('_G.perf_n = 0 _G.perf_on = true local function tick() if not _G.perf_on then return end _G.perf_n = _G.perf_n + 1 '
           f'local w = hl.get_window("address:{addr}") local c = hl.get_cursor_pos() local a = w.at.x + w.at.y + w.size.x + w.size.y + c.x '
           'hl.timer(tick, { timeout = 40, type = "oneshot" }) end hl.timer(tick, { timeout = 1, type = "oneshot" })')
    t = measure("40 ms timer doing a watch-size look")
    n = st.lua_value("_G.perf_n"); st.lua("_G.perf_on = false")
    time.sleep(0.2)
    print(f"   ticks {n}: about {(t-base)*1000/25:.0f} us of Hyprland CPU per tick", flush=True)
st.lua("_G.perf_on = nil _G.perf_n = nil _G.perf_fired = nil")
