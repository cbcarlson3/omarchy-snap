#!/usr/bin/env python3
"""Where does the cost of a 40 ms Lua tick go? Compare ways of ticking."""
import importlib.machinery, importlib.util, os, sys, time, subprocess, statistics
loader = importlib.machinery.SourceFileLoader("snaptest", os.path.expanduser("~/.local/bin/snap-test"))
spec = importlib.util.spec_from_loader("snaptest", loader); st = importlib.util.module_from_spec(spec); loader.exec_module(st)
HYPR = int(subprocess.check_output(["pgrep", "-x", "Hyprland"]).split()[0])
def cpu(): return time.clock_gettime_ns(((~HYPR) << 3) | 2)
def wakes():
    for line in open(f"/proc/{HYPR}/task/{HYPR}/status"):
        if line.startswith("voluntary_ctxt_switches"): return int(line.split()[1])
SECONDS = float(os.environ.get("SECONDS_EACH", "8"))
ROUNDS = int(os.environ.get("ROUNDS", "4"))
addr = st.clients()[0]["address"]
WORK = f'local w = hl.get_window("address:{addr}") local c = hl.get_cursor_pos() local a = w.at.x + w.at.y + w.size.x + w.size.y + c.x '
VARIANTS = {
  "idle": None,
  "oneshot chain + look (as now)": ('_G.perf_on = true local function tick() if not _G.perf_on then return end ' + WORK +
        'hl.timer(tick, { timeout = 40, type = "oneshot" }) end hl.timer(tick, { timeout = 1, type = "oneshot" })', '_G.perf_on = false'),
  "oneshot chain, empty": ('_G.perf_on = true local function tick() if not _G.perf_on then return end '
        'hl.timer(tick, { timeout = 40, type = "oneshot" }) end hl.timer(tick, { timeout = 1, type = "oneshot" })', '_G.perf_on = false'),
  "one repeat timer + look": ('_G.perf_t = hl.timer(function() ' + WORK + ' end, { timeout = 40, type = "repeat" })', '_G.perf_t:set_enabled(false) _G.perf_t = nil'),
  "one repeat timer, empty": ('_G.perf_t = hl.timer(function() end, { timeout = 40, type = "repeat" })', '_G.perf_t:set_enabled(false) _G.perf_t = nil'),
}
only = sys.argv[1:]
res = {k: [] for k in VARIANTS}
for rep in range(ROUNDS):
    for name, v in VARIANTS.items():
        if only and not any(o in name for o in only) and name != "idle": continue
        if v: st.lua(v[0])
        time.sleep(0.3)
        c0 = st.cursor(); time.sleep(0.1)
        a, w, t = cpu(), wakes(), time.monotonic(); time.sleep(SECONDS)
        b, w2, dt = cpu(), wakes(), time.monotonic() - t
        time.sleep(0.1); moved = st.cursor() != c0
        if v: st.lua(v[1])
        if not moved: res[name].append(((b-a)/1e6/dt, (w2-w)/dt))
        print(f"{name:<32} {(b-a)/1e6/dt:6.2f} ms/s {(w2-w)/dt:6.1f} wakes/s" + ("  (disturbed, dropped)" if moved else ""), flush=True)
print("--- medians of undisturbed rounds")
base = statistics.median([r[0] for r in res["idle"]]) if res["idle"] else 0
for name, rows in res.items():
    if rows:
        m = statistics.median([r[0] for r in rows]); wk = statistics.median([r[1] for r in rows])
        print(f"{name:<32} {m:6.2f} ms/s {wk:6.1f} wakes/s  n={len(rows)}  -> {(m-base)*1000/25:6.0f} us per tick over idle")
