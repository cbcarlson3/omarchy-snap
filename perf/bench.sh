#!/bin/bash
# micro-benchmarks of the Lua API calls snap.lua makes, run inside Hyprland (read-only calls)
b() { # name, setup, body, n
  local out
  out=$(hyprctl eval "$2 local n=$4 local t=os.clock() for i=1,n do $3 end error(string.format('%.2f', (os.clock()-t)/n*1e6), 0)")
  printf '%-44s %s us/call\n' "$1" "${out#error: }"
}
A=$(hyprctl -j clients | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["address"])')
b "empty loop"                    ""  "" 200000
b "hl.get_cursor_pos()"           ""  "local c=hl.get_cursor_pos()" 50000
b "hl.get_monitor_at_cursor()"    ""  "local m=hl.get_monitor_at_cursor()" 50000
b "hl.get_window(address)"        ""  "local w=hl.get_window('address:$A')" 50000
b "w.at.x + w.size.x (4 fields)"  "local w=hl.get_window('address:$A')" "local a=w.at.x+w.at.y+w.size.x+w.size.y" 50000
b "w.floating, w.fullscreen"      "local w=hl.get_window('address:$A')" "local a=w.floating==true and (w.fullscreen or 0)==0" 50000
b "w.tags"                        "local w=hl.get_window('address:$A')" "local a=w.tags" 50000
b "m.position.x, m.width, m.scale, m.transform" "local m=hl.get_monitor_at_cursor()" "local a=m.position.x+m.position.y+m.width/m.scale+m.height/m.scale+(m.transform or 0)" 50000
b "m.reserved"                    "local m=hl.get_monitor_at_cursor()" "local a=m.reserved" 50000
b "pcall(hl.get_config gaps_out)" ""  "local ok,v=pcall(hl.get_config,'general.gaps_out')" 50000
b "pcall(hl.get_config gaps_in)"  ""  "local ok,v=pcall(hl.get_config,'general.gaps_in')" 50000
b "window_snap.zone(m,c,false)"    "local m=hl.get_monitor_at_cursor() local c=hl.get_cursor_pos()" "local z=window_snap.zone(m,c,false)" 50000
b "hl.get_windows()"              ""  "local w=hl.get_windows()" 5000
b "hl.get_active_window()"        ""  "local w=hl.get_active_window()" 50000
b "log line (open/append/close on tmpfs)" "local P=os.getenv('XDG_RUNTIME_DIR')..'/perf-bench.log'" "local f=io.open(P,'a') f:write(os.date('%H:%M:%S '),'drag started','\n') f:close()" 5000
b "size file rewrite (2 rows, tmpfs)" "local P=os.getenv('XDG_RUNTIME_DIR')..'/perf-bench.sizes'" "local f=io.open(P,'w') for k=1,2 do f:write(string.format('%s %d %d %d %d %d %d\n','0x55d026039150',12,68,749,370,749,784)) end f:close()" 5000
rm -f $XDG_RUNTIME_DIR/perf-bench.log $XDG_RUNTIME_DIR/perf-bench.sizes
