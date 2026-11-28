-- Tests for snap.lua that need no desktop: they run it against a pretend Hyprland.
--
--   lua ~/.config/hypr/snap-test.lua        (or: snap-test unit)
--
-- The pretend Hyprland below copies what the real one was measured to do
-- (2026-11-28, Hyprland 0.56.2, with a virtual mouse):
--   * pointer movement inside one whole pixel is ignored altogether;
--   * a dragged window sits at round(start + pointer travel), and is only moved
--     once the pointer is also a whole pixel from where the window last moved
--     (so a resting pointer can be almost 2 px ahead of the window);
--   * moving the pointer by command is never ignored, and drags the window
--     along just like a real move;
--   * the titlebar plugin starts its drag at the first movement that counts;
--   * "window.active" fires on a focus change, when a drag begins, and when it ends;
--   * a closing window fires "window.close" (address still known), then
--     "window.destroy" (address already gone);
--   * resizing a window grows it around its middle, rounding each edge on its own.
-- The real-drag tests (snap-test live) check that the real thing still agrees.
--
-- Hyprland does not load this file: nothing requires it.

local here = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
local SNAP = os.getenv("SNAP_LUA") or (here .. "/snap.lua")

local passed, failed = 0, 0
local function check(name, ok, detail)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    print("FAIL  " .. name .. (detail and ("  [" .. tostring(detail) .. "]") or ""))
  end
end
local function eq(name, got, want)
  check(name, got == want, "got " .. tostring(got) .. ", want " .. tostring(want))
end

local function round(n) return math.floor(n + 0.5) end

-- Logs and remembered sizes go to a scratch folder, never the real ones.
local scratch = os.tmpname()
os.remove(scratch)
os.execute("mkdir -p '" .. scratch .. "'")
local real_getenv = os.getenv
os.getenv = function(key)
  if key == "XDG_RUNTIME_DIR" then return scratch end
  return real_getenv(key)
end

local function read(name)
  local file = io.open(scratch .. "/" .. name, "r")
  if not file then return "" end
  local text = file:read("a")
  file:close()
  return text
end

local function count(text, pattern)
  local n = 0
  for _ in text:gmatch(pattern) do n = n + 1 end
  return n
end

------------------------------------------------------------------------------
-- The pretend Hyprland
------------------------------------------------------------------------------

local function new_world(opts)
  opts = opts or {}
  os.remove(scratch .. "/snap.log")
  if not opts.keep_sizes then os.remove(scratch .. "/snap-sizes") end

  local W = {
    now = 0, timers = {}, handlers = {}, windows = {}, sent = {}, warps = 0,
    cursor = { x = 700, y = 420 },
    monitors = { {
      name = "eDP-1", width = 1920, height = 1080, scale = 1.25, transform = 0,
      position = { x = 0, y = 0 }, reserved = { top = 26, left = 0, right = 0, bottom = 0 },
    } },
    config = {
      ["general.gaps_out"] = { top = 10, left = 10, right = 10, bottom = 10 },
      ["general.gaps_in"] = { top = 5, left = 5, right = 5, bottom = 5 },
      ["general.border_size"] = 2,
      ["plugin.hyprbars.bar_height"] = 30,
      ["general.snap.enabled"] = false,
      ["general.snap.window_gap"] = 10,
      ["general.snap.monitor_gap"] = 10,
    },
    active = nil,        -- focused window
    drag = nil,          -- Hyprland's own drag: { w, bx, by, px, py, lx, ly, resize }
    pending = nil,       -- titlebar pressed, drag starts at the first movement
    can_warp = true,     -- false = like cursor.no_warps
    mute_end = false,    -- true = do not announce the end of a drag
    serial = 0,
  }
  for key, value in pairs(opts.config or {}) do W.config[key] = value end
  if opts.monitors then W.monitors = opts.monitors end

  function W:size(m)
    local mw, mh = m.width / m.scale, m.height / m.scale
    if m.transform % 2 == 1 then mw, mh = mh, mw end
    return mw, mh
  end

  function W:monitor_at(x, y)
    for _, m in ipairs(self.monitors) do
      local mw, mh = self:size(m)
      if x >= m.position.x and x < m.position.x + mw and y >= m.position.y and y < m.position.y + mh then return m end
    end
    return nil
  end

  function W:emit(name, ...)
    for _, fn in ipairs(self.handlers[name] or {}) do fn(...) end
  end

  function W:window(address, x, y, width, height, extra)
    local w = { address = address, at = { x = x, y = y }, size = { x = width, y = height },
                floating = true, fullscreen = 0, tags = { "omarchy-floating-workspace", "omarchy-mode-opened*" },
                monitor = self.monitors[1] }
    for key, value in pairs(extra or {}) do w[key] = value end
    self.windows[address] = w
    return w
  end

  -- Every pointer movement, by hand or by command (`forced`), lands here.
  function W:pointer_to(x, y, forced)
    local here_m = self:monitor_at(self.cursor.x, self.cursor.y) or self.monitors[1]
    if not self:monitor_at(x, y) then
      -- Off every screen: stop at the edge of the screen the pointer is on.
      local mw, mh = self:size(here_m)
      x = math.max(here_m.position.x, math.min(here_m.position.x + mw - 1e-9, x))
      y = math.max(here_m.position.y, math.min(here_m.position.y + mh - 1e-9, y))
    end
    self.cursor.x, self.cursor.y = x, y

    -- Hyprland looks no further unless the pointer is in a new whole pixel.
    local px, py = math.floor(x), math.floor(y)
    local same = px == self.pixel_x and py == self.pixel_y
    self.pixel_x, self.pixel_y = px, py
    if same and not forced then return end

    if self.pending then
      -- The titlebar plugin starts the drag at the first movement after the press.
      local w = self.pending
      self.pending = nil
      self:begin_drag(w)
      return
    end

    local d = self.drag
    if d and (math.abs(x - d.lx) >= 1 or math.abs(y - d.ly) >= 1) then
      d.lx, d.ly = x, y
      if d.resize then
        d.w.size.x, d.w.size.y = math.max(50, round(d.sw + (x - d.bx))), math.max(50, round(d.sh + (y - d.by)))
      else
        local nx, ny = d.px + (x - d.bx), d.py + (y - d.by)
        if self.config["general.snap.enabled"] then
          -- Hyprland's own edge snapping: hold the window at the left screen edge.
          if math.abs(nx) <= self.config["general.snap.monitor_gap"] then nx = 0 end
        end
        d.w.at.x, d.w.at.y = round(nx), round(ny)
      end
    end
  end

  function W:begin_drag(w, resize)
    self.drag = { w = w, bx = self.cursor.x, by = self.cursor.y, px = w.at.x, py = w.at.y,
                  lx = self.cursor.x, ly = self.cursor.y, resize = resize, sw = w.size.x, sh = w.size.y }
    self.active = w
    self:emit("window.active", w, 7)
  end

  function W:focus(w, reason)
    if self.active ~= w then
      self.active = w
      self:emit("window.active", w, reason or 5)
    end
  end

  -- What the person does -----------------------------------------------------
  function W:press_titlebar(w)
    self:focus(w, 5)
    self.pending = w
  end

  function W:super_press(w, resize)  -- SUPER + left (or right) button: the drag starts with the press
    self:begin_drag(w, resize)
  end

  function W:release()
    self.pending = nil
    local d = self.drag
    if d then
      self.drag = nil
      if not self.mute_end then self:emit("window.active", d.w, 7) end
    end
  end

  function W:close(w)
    if self.drag and self.drag.w == w then self.drag = nil end
    if self.active == w then self.active = nil end
    self:emit("window.close", w)
    self.windows[w.address] = nil
    self:emit("window.destroy", {})   -- by now Hyprland no longer knows its address
  end

  -- Time ---------------------------------------------------------------------
  function W:run(ms)
    local target = self.now + ms
    while true do
      local best = nil
      for i, t in ipairs(self.timers) do
        if t.at <= target and (not best or t.at < self.timers[best].at
            or (t.at == self.timers[best].at and t.id < self.timers[best].id)) then
          best = i
        end
      end
      if not best then break end
      local t = table.remove(self.timers, best)
      self.now = t.at
      t.fn()
    end
    self.now = target
  end

  -- Move the pointer by (dx, dy) over `ms`, in small steps like a touchpad (125 a second).
  function W:glide(dx, dy, ms)
    local steps = math.max(1, math.floor(ms / 8))
    for _ = 1, steps do
      self:pointer_to(self.cursor.x + dx / steps, self.cursor.y + dy / steps)
      self:run(8)
    end
  end

  function W:glide_to(x, y, ms)
    self:glide(x - self.cursor.x, y - self.cursor.y, ms)
  end

  -- The hl API ---------------------------------------------------------------
  local function target(spec)
    local w = spec.window
    if type(w) == "string" then w = W.windows[w:gsub("^address:", "")] end
    return w
  end

  local hl = { dsp = { cursor = {}, window = {} } }
  function hl.get_config(key) return W.config[key] end
  function hl.get_window(selector) return W.windows[(selector:gsub("^address:", ""))] end
  function hl.get_active_window() return W.active end
  function hl.get_cursor_pos() return { x = W.cursor.x, y = W.cursor.y } end
  function hl.get_monitor_at_cursor() return W:monitor_at(W.cursor.x, W.cursor.y) end
  function hl.get_monitor_at(x, y) return W:monitor_at(x, y) end
  function hl.get_monitors() return W.monitors end
  function hl.on(name, fn)
    W.handlers[name] = W.handlers[name] or {}
    table.insert(W.handlers[name], fn)
    return {}
  end
  function hl.timer(fn, o)
    assert(o.type == "oneshot" and o.timeout >= 1, "only oneshot timers of 1 ms or more are used")
    W.serial = W.serial + 1
    table.insert(W.timers, { at = W.now + o.timeout, fn = fn, id = W.serial })
    return {}
  end
  function hl.layer_rule() return {} end
  function hl.dispatch(d) return d() end
  function hl.dsp.event(text) return function() table.insert(W.sent, text) end end
  function hl.dsp.cursor.move(spec)
    return function()
      W.warps = W.warps + 1
      if W.can_warp then W:pointer_to(spec.x, spec.y, true) end
    end
  end
  -- Like the real thing: a window is resized around its middle and each edge is
  -- rounded on its own (halves away from zero), so across the zero line it
  -- comes out 1 px too big.
  local function away(n) return n >= 0 and math.floor(n + 0.5) or -math.floor(-n + 0.5) end
  function hl.dsp.window.resize(spec)
    return function()
      local w = target(spec)
      if not w then return end
      local dx, dy = spec.x - w.size.x, spec.y - w.size.y
      local left, right = away(w.at.x - dx / 2), away(w.at.x + w.size.x + dx / 2)
      local top, bottom = away(w.at.y - dy / 2), away(w.at.y + w.size.y + dy / 2)
      w.at.x, w.at.y, w.size.x, w.size.y = left, top, right - left, bottom - top
    end
  end
  function hl.dsp.window.move(spec)
    return function()
      local w = target(spec)
      if w then w.at.x, w.at.y = spec.x, spec.y end
    end
  end
  W.hl = hl

  function W:load()
    _G.hl = self.hl
    _G.chris_snap, _G.chris_snap_zone, _G.chris_snap_stats = nil, nil, nil
    dofile(SNAP)
    self.zone = _G.chris_snap_zone
    self.stats = _G.chris_snap_stats
  end

  function W:log() return read("snap.log") end
  function W:last_sent() return self.sent[#self.sent] end
  function W:state() return (self.stats():match("state=(%a+)")) end

  W:load()
  return W
end

-- A 600x400 window at 300,200 with the pointer pressing its titlebar, 100 px in.
local function grabbed(W, extra)
  local w = W:window("0xaaa", 300, 200, 600, 400, extra)
  W:pointer_to(400, 185)
  W:press_titlebar(w)
  W:run(100)
  return w
end

local function geometry(w) return w.at.x .. "," .. w.at.y .. " " .. w.size.x .. "x" .. w.size.y end

------------------------------------------------------------------------------
-- Zones: only the pointer counts
------------------------------------------------------------------------------
do
  local W = new_world()
  local m = W.monitors[1]  -- 1536 x 864 logical
  local function z(x, y, keep) return W.zone(m, { x = x, y = y }, keep) end

  eq("zone: right edge, middle", z(1535.99, 430), "right")
  eq("zone: 15 px off the right edge still counts", z(1521, 430), "right")
  eq("zone: 25 px off the right edge does not", z(1511, 430), nil)
  eq("zone: 25 px off but the box is already up (no flicker)", z(1511, 430, true), "right")
  eq("zone: 35 px off, box up", z(1501, 430, true), nil)
  eq("zone: left edge, middle", z(0, 430), "left")
  eq("zone: top edge, middle = full", z(768, 0), "full")
  eq("zone: top edge at 19 px", z(768, 19), "full")
  eq("zone: 25 px below the top", z(768, 25), nil)
  eq("zone: top right corner", z(1535.99, 2), "top-right")
  eq("zone: top edge near the right corner", z(1400, 3), "top-right")
  eq("zone: top edge near the left corner", z(100, 3), "top-left")
  eq("zone: top edge, 30% in = full", z(1536 * 0.30, 3), "full")
  eq("zone: right edge, upper quarter", z(1535, 150), "top-right")
  eq("zone: right edge, just under the upper quarter", z(1535, 220), "right")
  eq("zone: right edge, lower quarter", z(1535, 700), "bottom-right")
  eq("zone: bottom right corner", z(1535.99, 863.99), "bottom-right")
  eq("zone: left edge, lower quarter", z(3, 800), "bottom-left")
  eq("zone: left edge, upper quarter", z(3, 100), "top-left")
  eq("zone: middle of the screen", z(768, 430), nil)
  eq("zone: bottom edge, middle", z(768, 863.99), nil)
  eq("zone: bottom edge, near the left corner", z(100, 863), "bottom-left")
  eq("zone: bottom edge, 300 px in", z(300, 863), nil)
  eq("zone: bottom edge, near the right corner", z(1450, 863), "bottom-right")
  -- The drag from Chris's log that wrongly snapped: pointer far from any edge.
  eq("zone: pointer at 1044,364 (window hanging past the right edge)", z(1044, 364), nil)
  eq("zone: pointer at 1193,240", z(1193, 240), nil)

  -- A second screen to the right, and a screen turned on its side.
  local right = { width = 2560, height = 1440, scale = 1, transform = 0, position = { x = 1536, y = 0 }, reserved = {} }
  eq("zone: left edge of a second screen", W.zone(right, { x = 1541, y = 700 }), "left")
  eq("zone: right edge of a second screen", W.zone(right, { x = 1536 + 2555, y = 700 }), "right")
  eq("zone: middle of a second screen", W.zone(right, { x = 1536 + 1280, y = 700 }), nil)
  local turned = { width = 1920, height = 1080, scale = 1, transform = 1, position = { x = 0, y = 0 }, reserved = {} }
  eq("zone: turned screen is 1080 wide", W.zone(turned, { x = 1075, y = 900 }), "right")
  eq("zone: turned screen, x = 1500 is off it", W.zone(turned, { x = 540, y = 960 }), nil)
end

------------------------------------------------------------------------------
-- Where each zone puts the window (numbers match the real desktop)
------------------------------------------------------------------------------
do
  local want = {
    ["left"] = "12,68 749x784", ["right"] = "775,68 749x784", ["full"] = "12,68 1512x784",
    ["top-left"] = "12,68 749x370", ["top-right"] = "775,68 749x370",
    ["bottom-left"] = "12,482 749x370", ["bottom-right"] = "775,482 749x370",
  }
  for where, box in pairs(want) do
    local W = new_world()
    local w = W:window("0xaaa", 300, 200, 600, 400)
    W.active = w
    _G.chris_snap(where)
    eq("geometry: " .. where, geometry(w), box)
  end

  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400, { tags = { "floating-window*" } })
  W.active = w
  _G.chris_snap("left")
  eq("geometry: left, window without a titlebar", geometry(w), "12,38 749x814")
end

------------------------------------------------------------------------------
-- Drags
------------------------------------------------------------------------------

-- The bug Chris saw: a slow drag was "ended" again and again. Button held throughout.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide(90, 0, 3000)      -- 30 px a second: the speed that fooled the old code
  W:run(700)                -- hold still
  W:glide(-40, 25, 1500)    -- back, slowly
  W:glide(300, 100, 600)    -- then quickly
  W:run(400)
  W:glide(2, 1, 1500)       -- barely moving at all
  eq("slow drag: followed", W:state(), "drag")
  eq("slow drag: started once", count(W:log(), "drag started"), 1)
  eq("slow drag: never ended while held", count(W:log(), "drop"), 0)
  eq("slow drag: size untouched", w.size.x .. "x" .. w.size.y, "600x400")
  check("slow drag: window still under the pointer",
    math.abs((W.cursor.x - w.at.x) - 100) <= 2 and math.abs((W.cursor.y - w.at.y) + 15) <= 2,
    "grip " .. (W.cursor.x - w.at.x) .. "," .. (W.cursor.y - w.at.y))
  eq("slow drag: no box in the middle of the screen", count(table.concat(W.sent, "\n"), "show"), 0)
  W:release()
  W:run(5)
  eq("slow drag: dropped in the middle = left alone", geometry(w):match(" (.*)"), "600x400")
  check("slow drag: logged as none", W:log():match("%-> none") ~= nil, W:log())
  W:run(3000)
  eq("slow drag: nothing left running", #W.timers, 0)
end

-- Resting with the button down, wherever inside a pixel the pointer happens to
-- stop. The window can then be almost 2 px behind the pointer, and a nudge that
-- is too small, going the other way, moves nothing: that once read as "button
-- let go" (found by the real-drag test, 2026-11-28).
do
  local ended, crept = 0, 0
  for i = 0, 59 do
    for _, half in ipairs({ "right", "left" }) do
      local W = new_world()
      -- On the right half the nudge goes left, so creep right; and the other way round.
      local x, way = 900, 1
      if half == "left" then x, way = 300, -1 end
      local w = W:window("0xaaa", x, 200, 600, 400)
      W:pointer_to(x + 100, 185)
      W:press_titlebar(w)
      W:run(100)
      W:glide(way * (40 + i * 0.137), 3 + i * 0.071, 1500 + i * 8)   -- slow, stopping at a different fraction each time
      W:run(120)
      local before = geometry(w)
      W:run(1500)                                                    -- rest: it asks again and again
      if count(W:log(), "drop") > 0 or W:state() ~= "drag" then ended = ended + 1 end
      if geometry(w) ~= before then crept = crept + 1 end
    end
  end
  eq("resting at 120 different sub-pixel spots: never taken for a let-go", ended, 0)
  eq("resting at 120 different sub-pixel spots: window never creeps", crept, 0)
end

-- Let go at the right edge without moving: snapped at once.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(1600, 430, 500)   -- past the edge: the pointer stops there
  W:run(300)
  check("right edge: pointer pinned at the edge", W.cursor.x > 1535.9 and W.cursor.x < 1536)
  eq("right edge: box shown", W:last_sent(), "snap-preview show 773 36 753 818")
  eq("right edge: not snapped while held", geometry(w):match(" (.*)"), "600x400")
  W:release()
  W:run(2)                     -- 2 ms after letting go
  eq("right edge: snapped 2 ms after letting go", geometry(w), "775,68 749x784")
  eq("right edge: box hidden", W:last_sent(), "snap-preview hide")
  check("right edge: logged", W:log():match("drop %(Hyprland said so%).*%-> right") ~= nil, W:log())
  eq("right edge: idle again", W:state(), "idle")
  W:run(2000)
  eq("right edge: nothing left running", #W.timers, 0)
end

-- Same, but Hyprland says nothing at the end: noticed because the pointer rests.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(1600, 430, 500)
  W:run(300)
  W.mute_end = true
  W:release()
  W:run(130)
  eq("no announcement: still snapped within 130 ms", geometry(w), "775,68 749x784")
  check("no announcement: logged as pointer at rest", W:log():match("drop %(pointer at rest%)") ~= nil, W:log())
end

-- Let go at the edge, then move away at once (and no announcement): the spot
-- where it was let go decides, not where the pointer went afterwards.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(1600, 430, 500)
  W:run(300)
  W.mute_end = true
  W:release()
  W:glide_to(700, 430, 150)
  W:run(100)
  eq("let go then moved away: still snaps right", geometry(w), "775,68 749x784")
  check("let go then moved away: logged as pointer moved on", W:log():match("drop %(pointer moved on%)") ~= nil, W:log())
end

-- Each zone, by real pointer travel.
do
  local spots = {
    ["left"] = { -50, 430, "12,68 749x784" }, ["top-left"] = { -50, 60, "12,68 749x370" },
    ["bottom-left"] = { -50, 900, "12,482 749x370" }, ["full"] = { 768, -50, "12,68 1512x784" },
    ["top-right"] = { 1700, -50, "775,68 749x370" }, ["bottom-right"] = { 1700, 900, "775,482 749x370" },
  }
  for where, s in pairs(spots) do
    local W = new_world()
    local w = grabbed(W)
    W:glide_to(s[1], s[2], 400)
    W:run(200)
    W:release()
    W:run(2)
    eq("drag to " .. where, geometry(w), s[3])
  end
end

-- A tall window hanging off the bottom, and a wide one pushed past the right
-- edge with the pointer well inside the screen: neither snaps.
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 60, 600, 784)
  W:pointer_to(400, 45)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(700, 500, 400)   -- window now reaches far below the screen
  W:run(300)
  eq("tall window off the bottom: no box", count(table.concat(W.sent, "\n"), "show"), 0)
  W:release()
  W:run(2)
  eq("tall window off the bottom: left alone", w.size.x .. "x" .. w.size.y, "600x784")

  W = new_world()
  w = W:window("0xaaa", 12, 68, 749, 784)
  W:pointer_to(255, 59)       -- same grip as in Chris's log: pointer 243 px in from the left
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(1044, 364, 500)  -- window's right side is now 14 px past the screen edge
  W:run(300)
  check("pushed past the right edge: window does hang off", w.at.x + w.size.x > 1536, geometry(w))
  eq("pushed past the right edge: no box", count(table.concat(W.sent, "\n"), "show"), 0)
  W:release()
  W:run(2)
  eq("pushed past the right edge: left alone", w.size.x .. "x" .. w.size.y, "749x784")
end

-- Un-snap: drag a snapped window to the middle and it gets its old size back,
-- with the pointer over the same part of the titlebar.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(50)
  eq("un-snap: snapped left first", geometry(w), "12,68 749x784")
  check("un-snap: size remembered in the file", read("snap-sizes"):match("^0xaaa 12 68 749 784 600 400") ~= nil, read("snap-sizes"))

  W:pointer_to(12 + 375, 53)   -- halfway along its titlebar
  W:press_titlebar(w)
  W:run(700)
  W:glide_to(800, 400, 400)
  W:run(200)
  eq("un-snap: keeps the snapped size while dragged", w.size.x .. "x" .. w.size.y, "749x784")
  local share = (W.cursor.x - w.at.x) / w.size.x   -- how far along the titlebar the pointer is (about half)
  local height = w.at.y
  W:release()
  W:run(2)
  eq("un-snap: old size back", w.size.x .. "x" .. w.size.y, "600x400")
  check("un-snap: pointer still as far along the titlebar", math.abs((W.cursor.x - w.at.x) / w.size.x - share) < 0.01,
    "was " .. share .. " of the way along, now " .. (W.cursor.x - w.at.x) / w.size.x)
  eq("un-snap: titlebar stays at the same height", w.at.y, height)
  eq("un-snap: forgotten in the file", read("snap-sizes"), "")
  check("un-snap: logged", W:log():match("%-> un%-snapped") ~= nil, W:log())
end

-- Snapped, then dragged to another zone: the size from before the first snap is kept.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(700)
  W:pointer_to(300, 53)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(1700, 430, 400)
  W:release()
  W:run(700)
  eq("left then right: snapped right", geometry(w), "775,68 749x784")
  W:pointer_to(1000, 53)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(800, 400, 400)
  W:release()
  W:run(2)
  eq("left then right then middle: first size back", w.size.x .. "x" .. w.size.y, "600x400")
end

-- A shaky click on a snapped window's titlebar must not un-snap it.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(700)
  W:pointer_to(300, 53)
  W:press_titlebar(w)
  W:run(50)
  W:glide(4, 3, 60)
  W:run(100)
  W:release()
  W:run(2)
  eq("shaky click on a snapped window: back in its slot", geometry(w), "12,68 749x784")
  check("shaky click on a snapped window: still remembered", read("snap-sizes") ~= "")
end

-- A shaky click right at the left screen edge must not snap.
do
  local W = new_world()
  local w = W:window("0xaaa", -80, 200, 600, 400)
  W:pointer_to(8, 185)
  W:press_titlebar(w)
  W:run(50)
  W:glide(3, 2, 60)
  W:run(300)
  eq("shaky click at the screen edge: no box", count(table.concat(W.sent, "\n"), "show"), 0)
  W:release()
  W:run(2)
  eq("shaky click at the screen edge: left alone", w.size.x .. "x" .. w.size.y, "600x400")
end

-- Hold still for a long time in the middle of a drag, then carry on.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide(60, 40, 300)
  local before = geometry(w)
  W:run(6000)
  eq("long pause: still followed", W:state(), "drag")
  eq("long pause: window did not creep", geometry(w), before)
  eq("long pause: never ended", count(W:log(), "drop"), 0)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(2)
  eq("long pause: then snaps left", geometry(w), "12,68 749x784")
end

-- Press the titlebar, wait a long time, then drag.
do
  local W = new_world()
  local w = grabbed(W)
  W:run(5000)
  eq("press and wait: nothing running while waiting", #W.timers, 0)
  W:glide_to(1700, 430, 500)
  W:release()
  W:run(2)
  eq("press and wait: drag still caught", geometry(w), "775,68 749x784")
end

-- A window that already has focus (no focus change at the press).
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:focus(w)
  W:run(3000)
  eq("focused window: idle before the drag", #W.timers, 0)
  W:pointer_to(400, 185)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(768, -20, 400)
  W:run(200)
  eq("focused window: box shown for full", W:last_sent(), "snap-preview show 10 36 1516 818")
  W:release()
  W:run(2)
  eq("focused window: snapped full", geometry(w), "12,68 1512x784")
end

-- SUPER + drag on a window that did not have focus: one announcement only.
do
  local W = new_world()
  local other = W:window("0xbbb", 900, 300, 400, 300)
  W:focus(other)
  W:run(3000)
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:pointer_to(500, 400)
  W:super_press(w)
  W:run(30)
  W:glide_to(-50, 430, 400)
  W:run(200)
  eq("SUPER drag: followed", W:state(), "drag")
  W:release()
  W:run(2)
  eq("SUPER drag: snapped left", geometry(w), "12,68 749x784")
end

-- A plain click that only changes focus: the pointer is never nudged.
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:pointer_to(500, 400)
  W:focus(w)
  W:run(100)
  W:glide(200, 100, 500)   -- the pointer wanders off, the window stays
  W:run(3000)
  eq("plain click: pointer never nudged", W.warps, 0)
  eq("plain click: no drag", count(W:log(), "drag started"), 0)
  eq("plain click: nothing left running", #W.timers, 0)
end

-- A focus change far from the pointer (keyboard): not even looked at.
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:pointer_to(1400, 800)
  W:focus(w)
  W:run(5)
  eq("keyboard focus: nothing left running", #W.timers, 0)
end

-- Tiled and maximized windows are never followed.
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400, { floating = false })
  W:pointer_to(500, 400)
  W:super_press(w)
  W:glide_to(-50, 430, 300)
  W:release()
  W:run(50)
  eq("tiled window: left alone", geometry(w):match(" (.*)"), "600x400")
  eq("tiled window: no drag", count(W:log(), "drag started"), 0)

  W = new_world()
  w = W:window("0xaaa", 12, 68, 1512, 784, { fullscreen = 1 })
  W:pointer_to(500, 400)
  W:super_press(w)
  W:glide_to(-50, 430, 300)
  W:release()
  W:run(50)
  eq("maximized window: no drag", count(W:log(), "drag started"), 0)
end

-- SUPER + right button resizes: that is not a move, so no snapping.
do
  local W = new_world()
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:focus(w)
  W:run(3000)
  W:pointer_to(880, 590)
  W:super_press(w, true)
  W:run(30)
  W:glide_to(1600, 700, 400)
  W:run(200)
  eq("resize drag: not followed", count(W:log(), "drag started"), 0)
  eq("resize drag: no box", count(table.concat(W.sent, "\n"), "show"), 0)
  W:release()
  W:run(2000)
  eq("resize drag: position untouched", w.at.x .. "," .. w.at.y, "300,200")
  eq("resize drag: nothing left running", #W.timers, 0)
end

-- The window is closed in the middle of a drag.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(1600, 430, 400)
  W:run(200)
  check("closed mid-drag: box was up", W:last_sent():match("show") ~= nil)
  W:close(w)
  W:run(200)
  eq("closed mid-drag: box hidden", W:last_sent(), "snap-preview hide")
  eq("closed mid-drag: no error logged", count(W:log(), "error"), 0)
  W:run(2000)
  eq("closed mid-drag: nothing left running", #W.timers, 0)
end

-- A snapped window is closed: its remembered size is dropped.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(700)
  check("closed while snapped: was remembered", read("snap-sizes") ~= "")
  W:close(w)
  eq("closed while snapped: forgotten", read("snap-sizes"), "")
end

-- Another window takes focus in the middle of a drag: the drag goes on.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide(100, 50, 300)
  local other = W:window("0xbbb", 900, 300, 400, 300)
  W.active = other
  W:emit("window.active", other, 3)
  W:run(100)
  eq("focus stolen mid-drag: still followed", W:state(), "drag")
  eq("focus stolen mid-drag: never ended", count(W:log(), "drop"), 0)
  W:glide_to(1700, 430, 400)
  W:release()
  W:run(2)
  eq("focus stolen mid-drag: still snaps", geometry(w), "775,68 749x784")
end

-- The preview messages: in order, repeated while up, hidden at the end.
do
  local W = new_world()
  eq("preview: nothing sent at start-up", #W.sent, 0)
  local w = grabbed(W)
  W:glide_to(1600, 430, 400)
  W:run(100)
  eq("preview: right", W:last_sent(), "snap-preview show 773 36 753 818")
  W:glide_to(1600, 100, 200)
  W:run(100)
  eq("preview: top-right", W:last_sent(), "snap-preview show 773 36 753 404")
  local n = #W.sent
  W:run(2200)                  -- pointer resting in the zone
  check("preview: repeated about once a second while up", #W.sent - n >= 2 and #W.sent - n <= 3, #W.sent - n)
  W:glide_to(1505, 100, 100)   -- 31 px from the edge: within the no-flicker margin
  W:run(100)
  eq("preview: stays up just outside the edge", W:last_sent(), "snap-preview show 773 36 753 404")
  W:glide_to(1300, 300, 200)
  W:run(100)
  eq("preview: hidden away from the edge", W:last_sent(), "snap-preview hide")
  W:release()
  W:run(50)
  eq("preview: no extra hide at the drop", count(table.concat(W.sent, "\n"), "hide"), 1)
end

-- Hyprland's own edge snapping switched on: the window sticks near an edge, and
-- that must not look like the button being let go.
do
  local W = new_world({ config = { ["general.snap.enabled"] = true } })
  local w = W:window("0xaaa", 300, 200, 600, 400)
  W:pointer_to(400, 185)
  W:press_titlebar(w)
  W:run(100)
  W:glide_to(105, 300, 400)    -- window's left side reaches the screen edge and sticks
  W:glide(-8, 0, 1500)         -- creep on: the window holds still, the pointer does not
  W:run(600)
  eq("own snapping on: still followed", W:state(), "drag")
  eq("own snapping on: never ended", count(W:log(), "drop"), 0)
  W:glide_to(-50, 430, 300)
  W:release()
  W:run(2)
  eq("own snapping on: then snaps left", geometry(w), "12,68 749x784")
end

-- The pointer cannot be moved by command (cursor.no_warps): no asking is
-- possible, so it goes by what it sees and by Hyprland's announcement.
do
  local W = new_world()
  W.can_warp = false
  local w = grabbed(W)
  W:glide(90, 0, 3000)         -- slow
  W:run(1500)                  -- and resting
  eq("cannot nudge: followed", W:state(), "drag")
  eq("cannot nudge: never ended while held", count(W:log(), "drop"), 0)
  W:glide_to(1600, 430, 400)
  W:release()
  W:run(2)
  eq("cannot nudge: announcement ends it", geometry(w), "775,68 749x784")

  W = new_world()
  W.can_warp = false
  W.mute_end = true
  w = grabbed(W)
  W:glide_to(1600, 430, 400)
  W:run(1000)
  W:release()
  W:run(1000)
  eq("cannot nudge, no announcement: waits while the pointer rests", geometry(w):match(" (.*)"), "600x400")
  W:glide(-10, 0, 100)
  W:run(100)
  eq("cannot nudge, no announcement: 10 px is not enough", geometry(w):match(" (.*)"), "600x400")
  W:glide(-30, 0, 100)
  W:run(100)
  eq("cannot nudge, no announcement: ends once the pointer has clearly left", geometry(w), "775,68 749x784")
end

-- A config reload starts the script from scratch: remembered sizes survive.
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(700)
  eq("reload: snapped left", geometry(w), "12,68 749x784")
  W.handlers, W.timers = {}, {}   -- the old script is gone
  W:load()                        -- and runs again
  W:pointer_to(300, 53)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(800, 400, 400)
  W:release()
  W:run(2)
  eq("reload: old size still comes back", w.size.x .. "x" .. w.size.y, "600x400")
end

-- Login: Hyprland is still starting, there are no screens yet, and a sizes file
-- may be left over from an earlier session. Nothing may be touched.
do
  local W = new_world()
  local file = io.open(scratch .. "/snap-sizes", "w")
  file:write("0xdead 12 68 749 784 600 400\n")
  file:close()
  local screens = W.monitors
  W.monitors = {}
  W.hl.get_window = function() error("get_window called during login") end
  W.hl.get_active_window = function() error("get_active_window called during login") end
  W.hl.dispatch = function() error("dispatch called during login") end
  W.handlers, W.timers = {}, {}
  local ok, err = pcall(function() W:load() end)
  check("login: loads without touching windows", ok, err)
  eq("login: stale sizes file removed", read("snap-sizes"), "")
  eq("login: no timer started", #W.timers, 0)
  eq("login: no error logged", count(W:log(), "error"), 0)
  W.monitors = screens
end

-- A snapped window resized by hand is no longer "snapped".
do
  local W = new_world()
  local w = grabbed(W)
  W:glide_to(-50, 430, 400)
  W:release()
  W:run(700)
  w.size.x, w.size.y = 900, 700   -- resized by hand
  W:pointer_to(300, 53)
  W:press_titlebar(w)
  W:run(50)
  W:glide_to(800, 400, 400)
  W:release()
  W:run(2)
  eq("resized by hand: keeps its new size", w.size.x .. "x" .. w.size.y, "900x700")
  eq("resized by hand: forgotten", read("snap-sizes"), "")
end

-- A second screen: the box and the snap land on the screen the pointer is on.
do
  local W = new_world({ monitors = {
    { name = "eDP-1", width = 1920, height = 1080, scale = 1.25, transform = 0, position = { x = 0, y = 0 },
      reserved = { top = 26, left = 0, right = 0, bottom = 0 } },
    { name = "DP-1", width = 2560, height = 1440, scale = 1, transform = 0, position = { x = 1536, y = 0 },
      reserved = { top = 26, left = 0, right = 0, bottom = 0 } },
  } })
  local w = grabbed(W)
  W:glide_to(1536 + 2560 + 50, 700, 600)   -- to the far right edge of the second screen
  W:run(200)
  eq("second screen: box on that screen", W:last_sent(), "snap-preview show 2821 36 1265 1394")
  W:release()
  W:run(2)
  eq("second screen: snapped to its right half", geometry(w), "2823,68 1261x1360")
end

os.execute("rm -rf '" .. scratch .. "'")
print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
