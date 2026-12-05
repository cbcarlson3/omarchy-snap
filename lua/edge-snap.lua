-- Edge Snap: Windows-style snapping for floating windows on Omarchy.
-- https://github.com/cbcarlson3/omarchy-snap (MIT licence)
--
-- Drag a floating window by its titlebar, or with SUPER + left drag. While you
-- drag, a see-through box shows where it will land. Let go with the pointer:
--   at the left or right edge of the screen        -> that half
--   ... in the top or bottom quarter of that edge  -> that quarter
--   at the top edge (away from the corners)        -> fill the screen
--   at the bottom edge, close to a corner          -> that quarter
-- Only the pointer counts, as in Windows: where the window itself hangs does not.
-- Drag a snapped window away from the edges and it goes back to its old size.
--
-- On a wide screen (21:9 and wider) the side edges give thirds instead of
-- halves, and the bottom edge gives the rest: its middle is the centre third,
-- either side of the middle is two thirds.
--
-- A window snapped beside one that is already snapped fills the space that one
-- leaves, so two windows never overlap after you have resized the first.
--
-- With `magnet = on`, a window dragged close to another one sticks to its side.
--
-- Settings: copy settings.example.conf (next to this folder) to
-- ~/.config/edge-snap.conf, change what you like, then run `hyprctl reload`.
--
-- How it knows about a drag (Hyprland has no drag events, and the titlebar
-- plugin hides the mouse button from key binds):
--   * Hyprland announces the focused window again the moment a drag begins and
--     the moment it ends (the "window.active" event). That wakes this code up.
--   * To be sure, it then asks Hyprland itself: it nudges the pointer 4 px and
--     straight back, before anything is drawn. If the window came along, it is
--     being dragged. If it stayed, the button is up. So a drag is never ended
--     early, and the snap happens the moment you let go.
-- Nothing runs while no window is being dragged: no timer, no helper program.
--
-- The preview box is drawn by SnapPreview.qml, the shell half of this plugin.
-- Each drag is logged to $XDG_RUNTIME_DIR/edge-snap.log (cleared on reboot).
-- Tests: tests/snap-test.

-- What you can change, with the defaults. Do not edit them here (an update
-- would undo it): put the ones you want different in ~/.config/edge-snap.conf.
local set = {
  edge = 20,             -- how close (px) the pointer must get to a screen edge
  corner = 25,           -- how much of each edge counts as a corner, in percent (0 = no corners)
  top_edge = "full",     -- the top edge fills the screen ("full"), or does nothing ("off")
  thirds = "auto",       -- thirds instead of halves: "auto" (wide screens only), "on", "off"
  fill_leftover = true,  -- a window snapped beside a snapped one fills the space left over
  restore_size = true,   -- dragging a snapped window away gives it its old size back
  assist = true,          -- offer other windows on the opposite side
  preview = true,        -- show the see-through box while dragging
  preview_opacity = 32,  -- how solid the box is, in percent (0 = outline only)
  magnet = false,        -- a dragged window sticks to the sides of other windows and of the screen
  magnet_distance = 10,  -- how close (px) it has to get before it sticks
}
local LIMITS = { edge = { 1, 200 }, corner = { 0, 45 }, preview_opacity = { 0, 100 }, magnet_distance = { 1, 40 } }
local CHOICES = { top_edge = { full = true, off = true }, thirds = { auto = true, on = true, off = true } }
local YES_NO = { on = true, yes = true, ["true"] = true, off = false, no = false, ["false"] = false }

local EDGE_KEEP = 12       -- once the box is up, this much further before it goes away (no flicker)
local CORNER_MIN = 160     -- a corner is never smaller than this many px
local WIDE = 2.0           -- a screen at least this many times wider than tall gets thirds (21:9 is 2.33)
local FILL_MIN = 200       -- never squeeze a window into leftover space narrower than this (px)
local TESTED = { ["0.56.2"] = true }  -- Hyprland versions the drag detection was tested on
local MIN_DRAG = 16        -- a drag shorter than this (px) is a click: it never snaps or un-snaps
local TICK_MS = 40         -- how often it looks while a window is being dragged
local WATCH_TICKS = 40     -- how long (ticks) it looks for a drag after a window gets focus
local NUDGE = 4            -- px the pointer is nudged to ask "still dragging?" (see held() for why 4)
local REST_TICKS = 2       -- pointer resting this many ticks -> ask
local DRIFT = 4            -- pointer this far (px) from its grip on the window -> ask
local DRIFT_SURE = 14      -- ...this far, and asking is not possible -> the drag is over
local KEEPALIVE_TICKS = 25 -- repeat the box to the shell this often (it hides the box if we go quiet)
local TITLEBAR_TAG = "omarchy-floating-workspace"  -- windows Omarchy gives a titlebar
-- Never a shared folder such as /tmp: another account on the PC could put a
-- link there under these names. Without XDG_RUNTIME_DIR, use your own cache folder.
local RUN = os.getenv("XDG_RUNTIME_DIR")
  or os.getenv("XDG_CACHE_HOME") or ((os.getenv("HOME") or "") .. "/.cache")
local LOG = RUN .. "/edge-snap.log"
local SIZES = RUN .. "/edge-snap-sizes"  -- remembered sizes, kept in a file so a config reload does not forget them
local SETTINGS = (os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")) .. "/edge-snap.conf"

local snapped = {}  -- window address -> { x, y, w, h = where it was snapped to, ow, oh = its size before }
local drag = nil    -- the drag being followed, or nil (fields are set in begin())
local watch = nil   -- a window that may be about to be dragged, or nil (fields are set in on_active())
local active = nil  -- address of the focused window, as Hyprland last announced it
local box = nil     -- the preview message last sent to the shell, or nil when the box is hidden
local box_age = 0   -- ticks since that message was sent
local stats = { ticks = 0, asks = 0 }  -- for the tests: proves nothing runs at rest

local function f(n) return math.floor((n or 0) + 0.5) end

local function log(line)
  local file = io.open(LOG, "a")
  if file then
    file:write(os.date("%H:%M:%S "), line, "\n")
    file:close()
  end
end

-- Read ~/.config/edge-snap.conf: lines of `name = value`, `#` starts a
-- comment. No file means the defaults. A line that makes no sense is skipped
-- and noted in the log; it never stops the snapping from working.
local function load_settings()
  local file = io.open(SETTINGS, "r")
  if not file then return end
  for text in file:lines() do
    local line = text:gsub("#.*$", "")
    local name, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if name then
      name = name:lower()
      value = value:lower():gsub("^[\"']", ""):gsub("[\"']$", "")
      local default = set[name]
      if default == nil then
        log("settings: there is no setting called '" .. name .. "'")
      elseif type(default) == "number" then
        local n = tonumber(value)
        if n then
          set[name] = math.max(LIMITS[name][1], math.min(LIMITS[name][2], n))
        else
          log("settings: " .. name .. " needs a number, not '" .. value .. "'")
        end
      elseif type(default) == "boolean" then
        if YES_NO[value] ~= nil then
          set[name] = YES_NO[value]
        else
          log("settings: " .. name .. " needs on or off, not '" .. value .. "'")
        end
      elseif CHOICES[name][value] then
        set[name] = value
      else
        log("settings: " .. name .. " cannot be '" .. value .. "'")
      end
    elseif line:match("%S") then
      log("settings: could not read the line '" .. line .. "'")
    end
  end
  file:close()
end
pcall(load_settings)

local function side(cfg, name)
  if type(cfg) == "table" then return cfg[name] or 0 end
  return tonumber(cfg) or 0
end

local function option(key, fallback)
  local ok, value = pcall(hl.get_config, key)
  if ok and value ~= nil then return value end
  return fallback
end

local function find(address)
  return hl.get_window("address:" .. address)
end

-- Only plain floating windows snap (not tiled, not fullscreen or maximized).
local function usable(w)
  return w.floating == true and (w.fullscreen or 0) == 0
end

-- Height of the titlebar drawn above the window, or 0 if it has none.
local function titlebar(w)
  for _, tag in ipairs(w.tags or {}) do
    if tag:gsub("%*$", "") == TITLEBAR_TAG then
      return tonumber(option("plugin.hyprbars.bar_height", 0)) or 0
    end
  end
  return 0
end

-- The monitor's size in logical pixels.
local function screen_size(m)
  local scale = m.scale or 1
  local mw, mh = m.width / scale, m.height / scale
  if (m.transform or 0) % 2 == 1 then mw, mh = mh, mw end
  return mw, mh
end

-- Which zone the pointer c is in on monitor m, or nil. `keep` is true while the
-- preview box is up: the edges then reach a little further, so the box does not
-- flicker when the pointer hovers right at the limit.
-- Does this screen get thirds instead of halves?
local function thirds(m)
  if set.thirds ~= "auto" then return set.thirds == "on" end
  local mw, mh = screen_size(m)
  return mw / mh >= WIDE
end

-- How far (px) a corner reaches along an edge that is `length` px long.
local function corner(length)
  if set.corner <= 0 then return 0 end
  return math.max(CORNER_MIN, length * set.corner / 100)
end

local function zone(m, c, keep)
  local mw, mh = screen_size(m)
  local x, y = c.x - m.position.x, c.y - m.position.y
  local edge = set.edge + (keep and EDGE_KEEP or 0)
  local corner_y, corner_x = corner(mh), corner(mw)
  local wide = thirds(m)
  -- With thirds, a side is a third of the screen and a corner a sixth.
  local piece, small = wide and "-third" or "", wide and "-sixth" or ""

  local left, right = x <= edge, x >= mw - edge
  if left or right then
    -- On a side edge: its top and bottom quarters are the corners.
    local name = left and "left" or "right"
    if y < corner_y then return "top-" .. name .. small end
    if y > mh - corner_y then return "bottom-" .. name .. small end
    return name .. piece
  end
  if y <= edge then
    if x < corner_x then return "top-left" .. small end
    if x > mw - corner_x then return "top-right" .. small end
    return set.top_edge == "full" and "full" or nil
  end
  if y >= mh - edge then
    if corner_x > 0 and x <= corner_x / 2 then return "bottom-left" .. small end
    if corner_x > 0 and x >= mw - corner_x / 2 then return "bottom-right" .. small end
    -- Between the corners the bottom edge does nothing (it is for parking a
    -- window half off the screen), except with thirds: then it gives the
    -- pieces the side edges cannot.
    if wide then
      if x < mw / 3 then return "left-two-thirds" end
      if x > mw * 2 / 3 then return "right-two-thirds" end
      return "center-third"
    end
  end
  return nil
end

-- The part of monitor m that windows may use (logical px): the screen minus
-- the bar and the outer gaps. Also returns the gap between two windows.
local function work(m)
  local mw, mh = screen_size(m)
  local res = m.reserved or {}
  local out = option("general.gaps_out", 0)
  local gin = side(option("general.gaps_in", 0), "left")

  local ax = m.position.x + (res.left or 0) + side(out, "left")
  local ay = m.position.y + (res.top or 0) + side(out, "top")
  local aw = mw - (res.left or 0) - (res.right or 0) - side(out, "left") - side(out, "right")
  local ah = mh - (res.top or 0) - (res.bottom or 0) - side(out, "top") - side(out, "bottom")
  return ax, ay, aw, ah, gin * 2
end

-- The box a zone covers on monitor m.
local function area(where, m)
  local ax, ay, aw, ah, gap = work(m)
  local half_w, half_h = (aw - gap) / 2, (ah - gap) / 2
  local x2, y2 = ax + half_w + gap, ay + half_h + gap
  local third = (aw - gap * 2) / 3
  local two = third * 2 + gap
  local t2, t3 = ax + third + gap, ax + two + gap

  return ({
    ["full"]         = { ax, ay, aw, ah },
    ["left"]         = { ax, ay, half_w, ah },
    ["right"]        = { x2, ay, half_w, ah },
    ["top-left"]     = { ax, ay, half_w, half_h },
    ["top-right"]    = { x2, ay, half_w, half_h },
    ["bottom-left"]  = { ax, y2, half_w, half_h },
    ["bottom-right"] = { x2, y2, half_w, half_h },

    ["left-third"]         = { ax, ay, third, ah },
    ["center-third"]       = { t2, ay, third, ah },
    ["right-third"]        = { t3, ay, third, ah },
    ["left-two-thirds"]    = { ax, ay, two, ah },
    ["right-two-thirds"]   = { t2, ay, two, ah },
    ["top-left-sixth"]     = { ax, ay, third, half_h },
    ["top-right-sixth"]    = { t3, ay, third, half_h },
    ["bottom-left-sixth"]  = { ax, y2, third, half_h },
    ["bottom-right-sixth"] = { t3, y2, third, half_h },
  })[where]
end

-- Put a window at an exact place and size. Hyprland resizes a floating window
-- around its middle and rounds each edge on its own, which leaves it 1 px too
-- wide when the window sits across the screen's zero line (dragged half off the
-- left or top). So: first put its middle where it will end up, then resize,
-- then set the exact place. (Measured: exact from 150 different starts.)
local function place(w, x, y, width, height)
  x, y, width, height = f(x), f(y), f(width), f(height)
  local function move(to_x, to_y)
    hl.dispatch(hl.dsp.window.move({ x = to_x, y = to_y, relative = false, window = w }))
  end
  move(x + (width - f(w.size.x)) // 2, y + (height - f(w.size.y)) // 2)
  hl.dispatch(hl.dsp.window.resize({ x = width, y = height, relative = false, window = w }))
  move(x, y)
end

-- Remembered sizes live in a small file: a config reload starts this script from scratch.
local function save_sizes()
  local file = io.open(SIZES, "w")
  if not file then return end
  for address, s in pairs(snapped) do
    file:write(string.format("%s %d %d %d %d %d %d\n", address, f(s.x), f(s.y), f(s.w), f(s.h), f(s.ow), f(s.oh)))
  end
  file:close()
end

local function load_sizes()
  local file = io.open(SIZES, "r")
  if not file then return end
  local stale = false
  for line in file:lines() do
    local address, x, y, w, h, ow, oh = line:match("^(%S+) (%-?%d+) (%-?%d+) (%d+) (%d+) (%d+) (%d+)$")
    if address and find(address) then
      snapped[address] = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h),
                           ow = tonumber(ow), oh = tonumber(oh) }
    else
      stale = true  -- a window that has since been closed
    end
  end
  file:close()
  if stale then save_sizes() end
end

local function forget(address)
  if snapped[address] then
    snapped[address] = nil
    save_sizes()
  end
end

local function border_size()
  return tonumber(option("general.border_size", 0)) or 0
end

-- Fill the space left over. `r` is the usual box for a zone at the left or
-- right side of monitor m, about to be given to window w. If a snapped window
-- already sits at the other side and does not end on one of the usual lines
-- (you made it wider or narrower), return a box that reaches up to it instead.
local function fill(r, m, w)
  local ax, _, aw, _, gap = work(m)
  local at_left = math.abs(r[1] - ax) < 1
  local at_right = math.abs(r[1] + r[3] - (ax + aw)) < 1
  if at_left == at_right then return r end  -- it spans the screen, or touches neither side

  local border = border_size()
  local workspace = w.workspace and w.workspace.id
  local taken = 0  -- how far in the widest window at the other side reaches (px)
  for address in pairs(snapped) do
    local n = address ~= w.address and find(address) or nil
    if n and usable(n) and n.workspace and n.workspace.id == workspace then
      -- Its box, with the border and titlebar drawn around it.
      local x0, x1 = n.at.x - border, n.at.x + n.size.x + border
      local y0, y1 = n.at.y - border - titlebar(n), n.at.y + n.size.y + border
      if y0 < r[2] + r[4] - 1 and y1 > r[2] + 1 then  -- beside the box, not above or below it
        local on_left, on_right = math.abs(x0 - ax) <= 3, math.abs(x1 - (ax + aw)) <= 3
        -- One that touches both sides fills the screen: it is not "at the other
        -- side", and counting it would hide the real neighbour in front of it.
        if on_left ~= on_right then
          if at_right and on_left then taken = math.max(taken, x1 - ax) end
          if at_left and on_right then taken = math.max(taken, ax + aw - x0) end
        end
      end
    end
  end
  if taken <= 0 then return r end

  -- A neighbour that ends on a usual line needs nothing special (and with
  -- thirds, one third taken must not turn the other side into two thirds).
  -- All the usual lines count, whatever `thirds` says now: a window snapped
  -- to a third before thirds were switched off was not resized by hand.
  local third = (aw - gap * 2) / 3
  for _, line in ipairs({ (aw - gap) / 2, third, third * 2 + gap }) do
    if math.abs(taken - line) <= 3 then return r end
  end
  local width = aw - taken - gap
  if width < math.max(FILL_MIN, aw * 0.15) then return r end  -- too little left: overlap instead
  return { at_right and (ax + aw - width) or ax, r[2], width, r[4] }
end

-- The box window w gets when it is let go in a zone on monitor m.
local function target(where, m, w)
  local r = area(where, m)
  if r and set.fill_leftover then r = fill(r, m, w) end
  return r
end

local function snap_to_rect(w, r)
  -- The border and titlebar are drawn outside the window, so leave room for them.
  local border = border_size()
  local bar = titlebar(w)
  local x, y = f(r[1] + border), f(r[2] + border + bar)
  local width, height = f(r[3] - border * 2), f(r[4] - border * 2 - bar)
  -- Snapping an already snapped window keeps the size from before the first snap.
  local old = snapped[w.address]
  snapped[w.address] = { x = x, y = y, w = width, h = height,
                         ow = old and old.ow or w.size.x, oh = old and old.oh or w.size.y }
  save_sizes()
  place(w, x, y, width, height)
end

local function snap(w, where, m)
  local r = target(where, m, w)
  if r then snap_to_rect(w, r) end
  return r
end

-- An offer is valid only for the drop that created it. QML sends the address
-- back after the window list may have changed; only Lua moves windows.
local offer, outside_click
local function assist_event(message)
  hl.dispatch(hl.dsp.event("edge-snap assist-" .. message))
end

local function close_offer(token)
  if offer and (not token or offer.token == token) then
    local old = offer
    offer = nil
    outside_click:set_enabled(false)
    assist_event("close " .. old.token)
  end
end

-- The layer only covers the companion slot. A non-consuming click binding
-- lets the original click through to the app (or wallpaper) that dismissed it.
outside_click = hl.bind("mouse:272", function()
  if not offer then return end
  local p, r = hl.get_cursor_pos(), offer.rect
  if p and (p.x < r[1] or p.y < r[2] or p.x >= r[1] + r[3] or p.y >= r[2] + r[4]) then
    close_offer()
  end
end, { non_consuming = true, ignore_mods = true })
outside_click:set_enabled(false)

local function eligible(w, o)
  return w and w.mapped ~= false and (not w.hidden or w.group)
    and w.workspace and w.workspace.id == o.workspace and w.monitor and w.monitor.name == o.monitor
end

local function make_offer(w, m, outer)
  if not set.assist or not outer or not w.workspace then return end
  local ax, ay, aw, ah, gap = work(m)
  local at_left = math.abs(outer[1] - ax) < 1
  local at_right = math.abs(outer[1] + outer[3] - ax - aw) < 1
  if at_left == at_right then return end  -- full width or centre third
  local left = at_left and outer[1] + outer[3] + gap or ax
  local right = at_right and outer[1] - gap or ax + aw
  if f(right) <= f(left) then return end
  local o = { anchor = w.address, workspace = w.workspace.id, monitor = m.name,
    rect = { f(left), f(ay), f(right) - f(left), f(ay + ah) - f(ay) }, allowed = {} }
  local candidates = {}
  for _, n in ipairs(hl.get_windows()) do
    if n.address ~= w.address and eligible(n, o) then
      candidates[#candidates + 1] = n
    end
  end
  if #candidates == 0 then return end
  table.sort(candidates, function(a, b) return (a.focus_history_id or 0) < (b.focus_history_id or 0) end)
  o.token = string.format("%08x%08x", math.random(0, 0x7fffffff), math.random(0, 0x7fffffff))
  offer = o
  outside_click:set_enabled(true)
  -- Socket2 limits individual event lengths. Keep every address, in batches.
  local batch = {}
  for i, n in ipairs(candidates) do
    o.allowed[n.address] = true
    batch[#batch + 1] = n.address
    if #batch == 32 or i == #candidates then
      assist_event("list " .. o.token .. " " .. table.concat(batch, ","))
      batch = {}
    end
  end
  local backdrop = option("decoration.blur.enabled", true) == false and " wallpaper" or ""
  assist_event(string.format("open %s %s %d %d %d %d", o.token, m.name, table.unpack(o.rect)) .. backdrop)
end

local function pick(token, address)
  local o = offer
  if not o or o.token ~= token or not o.allowed[address] then return end
  close_offer(token)
  local w, anchor = find(address), find(o.anchor)
  if not eligible(w, o) or not eligible(anchor, o) or not usable(anchor) then return end
  local s = snapped[o.anchor]
  if not s or math.abs(anchor.at.x - s.x) > 2 or math.abs(anchor.at.y - s.y) > 2
    or math.abs(anchor.size.x - s.w) > 2 or math.abs(anchor.size.y - s.h) > 2 then return end
  -- Group members share geometry until the selected window leaves the group.
  local group = w.group
  if group and group.size > 1 then
    group:remove(w)
    if w.group and w.group.size > 1 then return end
  end
  -- Only the chosen window leaves tiling or fullscreen.
  if (w.fullscreen or 0) ~= 0 then
    local mode = w.fullscreen == 1 and "maximized" or "fullscreen"
    hl.dispatch(hl.dsp.window.fullscreen({ window = w, mode = mode, action = "unset" }))
  end
  if not w.floating then hl.dispatch(hl.dsp.window.float({ window = w, action = "on" })) end
  if not usable(w) then return end
  snap_to_rect(w, o.rect)
  hl.dispatch(hl.dsp.window.alter_zorder({ window = w, mode = "top" }))
  hl.dispatch(hl.dsp.focus({ window = w }))
end

-- Show the preview box at r = { x, y, width, height }, or hide it (r = nil).
-- It goes to the shell as a Hyprland "custom" event: no program is started,
-- and the messages cannot overtake each other.
local function preview(r)
  local message = nil
  if r and set.preview then
    message = string.format("show %d %d %d %d %d", f(r[1]), f(r[2]), f(r[3]), f(r[4]), f(set.preview_opacity))
  end
  if message == box then
    box_age = box_age + 1
    if not message or box_age < KEEPALIVE_TICKS then return end
  end
  box, box_age = message, 0
  hl.dispatch(hl.dsp.event("edge-snap " .. (message or "hide")))
end

-- The magnet is Hyprland's own edge snapping, which is off unless asked for:
-- a dragged window sticks to the sides of other windows and of the screen,
-- keeping the usual gap. With `magnet = off` Hyprland's setting is left alone.
if set.magnet then
  pcall(hl.config, { general = { snap = {
    enabled = true, window_gap = set.magnet_distance, monitor_gap = set.magnet_distance, respect_gaps = true,
  } } })
end

-- How far to nudge the pointer when asking. Hyprland's edge snapping holds a
-- window still near an edge, so the nudge must be bigger than that.
local own_gap = 0
if option("general.snap.enabled", false) == true then
  own_gap = math.max(tonumber(option("general.snap.window_gap", 10)) or 10,
                     tonumber(option("general.snap.monitor_gap", 10)) or 10)
end
local reach = own_gap > 0 and (own_gap * 2 + NUDGE) or NUDGE
local drift_sure = math.max(DRIFT_SURE, own_gap + 4)

-- Is Hyprland dragging this window right now? Nudge the pointer toward the
-- middle of the screen (there is always room that way) and see if the window
-- comes along, then put the pointer back. Both moves happen before the next
-- frame is drawn, so nothing shows. Returns true, false, or nil when the
-- pointer would not move (then there is no telling).
--
-- Why 4 px: Hyprland only moves a dragged window when the pointer has crossed
-- into a new whole pixel AND is at least 1 px from where it last moved the
-- window. So a resting pointer can be almost 2 px ahead of the window, and a
-- 2 px nudge the other way would land within 1 px and move nothing (measured:
-- that looked like "button let go"). 4 px always clears it.
local function held(w)
  local c, m = hl.get_cursor_pos(), hl.get_monitor_at_cursor()
  if not (c and m) then return nil end
  stats.asks = stats.asks + 1
  local mw = screen_size(m)
  local step = (c.x - m.position.x > mw / 2) and -reach or reach
  local x, y, width, height = w.at.x, w.at.y, w.size.x, w.size.y

  hl.dispatch(hl.dsp.cursor.move({ x = c.x + step, y = c.y }))
  local nudged = hl.get_cursor_pos()
  local moved = w.at.x ~= x or w.at.y ~= y
  local resized = w.size.x ~= width or w.size.y ~= height
  hl.dispatch(hl.dsp.cursor.move({ x = c.x, y = c.y }))

  if not nudged or math.abs(nudged.x - c.x) < 1 then return nil end
  return moved and not resized  -- being resized is not being moved
end

-- A drag was confirmed: start following it.
local function begin(w, c)
  close_offer()
  watch = nil
  -- A window resized by hand since it was snapped is no longer "snapped".
  local s = snapped[w.address]
  if s and (math.abs(w.size.x - s.w) > 2 or math.abs(w.size.y - s.h) > 2) then forget(w.address) end
  drag = {
    address = w.address,
    gx = c.x - w.at.x, gy = c.y - w.at.y,  -- the grip: where on the window the pointer holds it
    sx = c.x, sy = c.y,                    -- where the pointer was when the drag began
    cx = c.x, cy = c.y,                    -- where the pointer was at the last look
    rest = 0,                              -- looks in a row with the pointer not moving
    far = false,                           -- the pointer has gone at least MIN_DRAG from the start
    ask = false,                           -- Hyprland announced a window: check the button now
    where = nil, screen = nil, rect = nil, -- the zone the pointer is in, on which screen, and its box
  }
  log("drag started")
end

-- The drag is over: snap the window, un-snap it, or leave it alone.
-- `at` is where the pointer was when the button was let go; `why` says how the
-- end was noticed (for the log).
local function finish(w, at, why)
  local d = drag
  drag = nil
  local m = hl.get_monitor_at(at.x, at.y) or hl.get_monitor_at_cursor()
  local wx, wy, ww, wh = w.at.x, w.at.y, w.size.x, w.size.y  -- where it was dropped, for the log
  local far = d.far or math.max(math.abs(at.x - d.sx), math.abs(at.y - d.sy)) >= MIN_DRAG
  local where = (m and far) and zone(m, at, d.where ~= nil) or nil
  preview(nil)

  local s = snapped[d.address]
  local did = "none"
  if where then
    local outer = snap(w, where, m)
    make_offer(w, m, outer)
    did = where
  elseif s and far and not set.restore_size then
    forget(d.address)
    did = "none (left its slot, size kept)"
  elseif s and far then
    -- Pulled off a snap: back to the old size, with the pointer still over the
    -- same part of the titlebar.
    forget(d.address)
    local share = math.min(1, math.max(0, (at.x - w.at.x) / math.max(1, w.size.x)))
    place(w, at.x - share * s.ow, w.at.y, s.ow, s.oh)
    did = "un-snapped"
  elseif s then
    -- Barely moved (a click on the titlebar): seat it back in its slot.
    place(w, s.x, s.y, s.w, s.h)
    did = "none (back in its slot)"
  end

  local px, py, sw, sh = f(at.x), f(at.y), 0, 0
  if m then
    px, py = f(at.x - m.position.x), f(at.y - m.position.y)
    sw, sh = screen_size(m)
  end
  log(string.format("drop (%s) pointer=%d,%d screen=%dx%d window=%d,%d %dx%d -> %s",
    why, px, py, f(sw), f(sh), f(wx), f(wy), f(ww), f(wh), did))
end

-- One look at the drag being followed. Returns true to look again next tick.
local function follow()
  local w = find(drag.address)
  local c, m = hl.get_cursor_pos(), hl.get_monitor_at_cursor()
  if not (w and c and m and usable(w)) then
    drag = nil
    preview(nil)
    log("drag given up (window closed or no longer floating)")
    return false
  end

  local moved = math.abs(c.x - drag.cx) > 0.5 or math.abs(c.y - drag.cy) > 0.5
  drag.rest = moved and 0 or drag.rest + 1
  drag.cx, drag.cy = c.x, c.y
  -- How far the pointer is from its grip on the window. Under 3 px while dragging.
  local drift = math.max(math.abs(c.x - w.at.x - drag.gx), math.abs(c.y - w.at.y - drag.gy))

  -- Is the button still down? Ask when Hyprland announced something, when the
  -- pointer has left the window behind, or when it rests (let go without moving).
  if drag.ask or drift > DRIFT or drag.rest >= REST_TICKS then
    local announced = drag.ask == "announced"
    local why = (announced and "Hyprland said so") or (drag.ask and "focus changed")
             or (drift > DRIFT and "pointer moved on") or "pointer at rest"
    drag.ask, drag.rest = false, 0
    local answer = held(w)
    if answer == false or (answer == nil and (announced or drift > drift_sure)) then
      -- Let go. If the pointer has already moved on, the window still marks the spot.
      local at = c
      if drift > DRIFT then at = { x = w.at.x + drag.gx, y = w.at.y + drag.gy } end
      finish(w, at, why)
      return false
    end
    if answer then
      drag.gx, drag.gy = c.x - w.at.x, c.y - w.at.y  -- still dragging: note the grip afresh
    end
  end

  if not drag.far and math.max(math.abs(c.x - drag.sx), math.abs(c.y - drag.sy)) >= MIN_DRAG then
    drag.far = true
  end
  -- Work the box out only when the pointer enters another zone (or screen).
  local where = drag.far and zone(m, c, drag.where ~= nil) or nil
  local screen = m.position.x .. "," .. m.position.y
  if where ~= drag.where or screen ~= drag.screen then
    drag.where, drag.screen = where, screen
    drag.rect = where and target(where, m, w) or nil
  end
  preview(drag.rect)
  return true
end

-- One look at a window that may be about to be dragged. Returns true to look again.
local function look()
  local w = find(watch.address)
  local c = hl.get_cursor_pos()
  if not (w and c and usable(w)) then
    watch = nil
    return false
  end

  if not watch.wx then
    -- First look. A drag starts with the pointer on the window or its titlebar.
    local pad = 60
    if c.x < w.at.x - pad or c.x > w.at.x + w.size.x + pad
        or c.y < w.at.y - pad or c.y > w.at.y + w.size.y + pad then
      watch = nil
      return false
    end
    watch.wx, watch.wy, watch.cx, watch.cy = w.at.x, w.at.y, c.x, c.y
    watch.width, watch.height = w.size.x, w.size.y
  end

  if w.size.x ~= watch.width or w.size.y ~= watch.height then
    watch = nil  -- it is being resized, not moved
    return false
  end

  -- Has the window moved, and by as much as the pointer?
  local dx, dy = w.at.x - watch.wx, w.at.y - watch.wy
  local window_moved = math.abs(dx) >= 2 or math.abs(dy) >= 2
  local together = math.abs(dx - (c.x - watch.cx)) <= 3 and math.abs(dy - (c.y - watch.cy)) <= 3

  if watch.ask or (window_moved and together) then
    watch.ask = false
    local answer = held(w)
    if answer or (answer == nil and window_moved and together) then
      begin(w, c)
      return true
    end
    watch.asked = watch.asked + 1
    if watch.asked >= 3 then
      watch = nil
      return false
    end
    watch.wx, watch.wy, watch.cx, watch.cy = w.at.x, w.at.y, c.x, c.y
  end

  watch.ticks = watch.ticks + 1
  if watch.ticks > WATCH_TICKS then
    watch = nil
    return false
  end
  return true
end

-- The timer loop. It only runs while a window is dragged or was just focused.
local serial = 0  -- the newest run; older timers that are still waiting do nothing

local function run()
  serial = serial + 1
  local mine = serial
  stats.ticks = stats.ticks + 1

  local again = false
  local ok, result = pcall(function()
    if drag then return follow() end
    if watch then return look() end
    return false
  end)
  if ok then
    again = result
  else
    log("error: " .. tostring(result))
    drag, watch = nil, nil
    pcall(preview, nil)
  end

  if again then
    hl.timer(function()
      if serial == mine then run() end
    end, { timeout = TICK_MS, type = "oneshot" })
  end
end

-- Look right away (in 1 ms, once Hyprland has finished what it is doing).
local function soon()
  serial = serial + 1
  local mine = serial
  hl.timer(function()
    if serial == mine then run() end
  end, { timeout = 1, type = "oneshot" })
end

-- Hyprland announces the focused window: on a real focus change, and also (for
-- the window that already has focus) when a drag begins and when it ends.
local function on_active(w)
  local address = w and w.address or nil
  local again = address ~= nil and address == active
  active = address
  -- Taking layer focus can briefly reactivate a window underneath the chooser.
  -- Outside clicks and new drags dismiss the offer directly.

  if drag then
    -- Probably the drag ending: check the button now, not at the next tick.
    drag.ask = (address == drag.address) and "announced" or true
    soon()
  elseif w and usable(w) then
    -- Announced again: most likely a drag beginning, so ask at once. Newly
    -- focused: just look for a while (a SUPER drag can start with the same click).
    watch = { address = address, ticks = 0, asked = 0, ask = again }
    soon()
  else
    watch = nil
  end
end

hl.on("window.active", function(w)
  local ok, err = pcall(on_active, w)
  if not ok then log("error: " .. tostring(err)) end
end)

-- A closed window is forgotten. ("window.close" still knows the address;
-- by "window.destroy" it is gone.)
hl.on("window.close", function(w)
  if not w or not w.address then return end
  if offer then
    offer.allowed[w.address] = nil
    if offer.anchor == w.address or not next(offer.allowed) then close_offer() end
  end
  pcall(forget, w.address)
end)

for _, event in ipairs({ "workspace.active", "workspace.special_active", "monitor.focused", "monitor.layout_changed" }) do
  hl.on(event, function() close_offer() end)
end
hl.on("window.move_to_workspace", function(w)
  if offer and w and (w.address == offer.anchor or offer.allowed[w.address]) then close_offer() end
end)
hl.layer_rule({ match = { namespace = "^edge-snap-assist$" }, blur = true, xray = true, no_anim = true, animation = "none" })

-- The box draws itself in and out, so Hyprland should not add its own fade.
hl.layer_rule({ match = { namespace = "^edge-snap-preview$" }, no_anim = true, animation = "none" })

-- Start-up. This file runs from scratch at login, and again after every config
-- reload. At login Hyprland is still starting (no screens yet) and there is
-- nothing to pick up; after a reload there is. A box left up by a reload in
-- the middle of a drag hides itself within 3 seconds (see the shell plugin).
pcall(function()
  if #hl.get_monitors() == 0 then
    os.remove(SIZES)  -- left over from an earlier session
    return
  end
  load_sizes()
  local w = hl.get_active_window()
  active = w and w.address or nil
end)
pcall(function()
  local file = io.open(LOG, "r")
  if not file then return end
  local size = file:seek("end")
  file:close()
  if size > 200000 then io.open(LOG, "w"):close() end  -- keep the log small
end)
-- Drag detection leans on how Hyprland behaves, so say when this one is new to us.
pcall(function()
  local version = type(hl.version) == "function" and hl.version() or hl.version
  version = tostring(version or ""):match("%d+%.%d+%.%d+")
  if version and not TESTED[version] then
    log("note: Edge Snap has not been tested on Hyprland " .. version .. " (tested on 0.56.2)")
  end
end)

-- For trying things by hand and for the tests (tests/snap-test):
--   hyprctl eval 'edge_snap.snap("right")'
_G.edge_snap = {
  pick = pick,
  cancel = function(token) if token then close_offer(token) end end,
  zone = zone,
  settings = set,
  snap = function(where)
    local w = hl.get_active_window()
    if w and usable(w) and w.monitor and snap(w, where, w.monitor) then close_offer() end
  end,
  stats = function()
    return string.format("ticks=%d asks=%d state=%s", stats.ticks, stats.asks,
      drag and "drag" or (watch and "watch" or "idle"))
  end,
}
