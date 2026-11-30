# Handoff (2026-11-30 night, dell3)

**Goal:** share the window snapping as a plugin on the Omarchy plugin marketplace (omarchyplugins.com), then
post a link and a short recording in Omarchy discussion #18145.

**START HERE next session:** Chris picked this plan on 2026-11-30 and went to sleep. Begin steps 1-4 in
`ROADMAP.md` straight away, on a new branch (confirm the name and the add-ons list with him first). Only step 5 (going public) and the
marketplace submission need his OK at the time.

**Why a plugin and not a pull request to Omarchy (checked 2026-11-30):**
- `omacom/omarchy` (default branch `quattro`) had 4,281 open pull requests.
- Five already add snapping (#18141, #18298, #18948, #19513, #19405). DHH had not reviewed any. #19513 is
  nearly this feature. There is also a snapping plugin, `felipecpaiva/omagnet` (discussion #17754).
- The marketplace (`omacom/omarchy-plugin-marketplace`) had 107 merged listings, so that route moves.

**State of the code:** working and tested by Chris, unchanged since 2026-11-28. `snap-test unit` 144 passed,
`snap-test live` 18 of 18. Live copies are on dell3; this repo holds copies:
- `hypr/snap.lua` goes in `~/.config/hypr/snap.lua`, loaded by `require("hypr.snap")` in `hyprland.lua`.
- `plugin/dhh.snap-preview/` goes in `~/.config/omarchy/plugins/dhh.snap-preview/`, listed in `~/.config/omarchy/shell.json`.
- `bin/snap-test` goes in `~/.local/bin/snap-test`, and `hypr/snap-test.lua` sits next to `snap.lua`.

**Chris's answers (2026-11-30 night):**
- Name: keep it simple, "Window Snap" (he also offered "Window Mode Snap"). Claude's reading: plugin id
  `cbcarlson3.window-snap`; confirm the exact spelling with him before renaming.
- Recording: made together. Chris screen records; Claude gives him pointers (what to show, how long).
- Before posting: go over with him what else could be added, while keeping it super simple. His view: simple
  snapping is what most people who want this want. Offer a short list, he picks. Do this early, before the README.
- He wants this done on 2026-12-01.

**Gotchas:**
- Drag detection relies on Hyprland 0.56.2 re-firing `window.active` (reason 7). dell3 is on 0.56.2; testers
  upstream are on 0.57.2. Run `snap-test live` after every Hyprland update.
- `snap-test live` needs a floating workspace. On a spare one: `hyprctl eval 'o.workspace_mode({ workspace = "5", mode = "floating" })'`,
  and `mode = "dwindle"` to put it back. `perf.py` does this itself (`SPARE=5`).
- A Super-dragged tiled window reports itself as floating. snap.lua ignores it because Hyprland animates its
  size as it lifts out. Letting go still does nothing (logged as `drag given up`).
- Edits to `SnapPreview.qml` need `omarchy restart shell`. Log: `$XDG_RUNTIME_DIR/snap.log`.
- Never send hundreds of `custom` events at once: Hyprland drops quickshell from its event socket.
- The `.bak-review` copies of the old code (not in git) are still in `~/.config`.
