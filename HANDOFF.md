# Handoff (2026-11-28, dell3)

**Goal:** Windows-style window snapping on Omarchy. Later, maybe a shareable Omarchy plugin or a suggestion to Omarchy itself.

**State:** working, tested by Chris. The live copies are on dell3, and this repo holds copies of them:
- `hypr/snap.lua` goes in `~/.config/hypr/snap.lua`, loaded by `require("hypr.snap")` in `hyprland.lua`.
- `plugin/dhh.snap-preview/` goes in `~/.config/omarchy/plugins/dhh.snap-preview/`, listed in `~/.config/omarchy/shell.json` plugins.
- `bin/snap-test` goes in `~/.local/bin/snap-test`, and `hypr/snap-test.lua` sits next to `snap.lua`.

**CPU review (Fable xhigh, paused 2026-11-28 at the usage limit; nothing was changed):**
- Before measurements only, with one run each way: snapping on vs off. See `perf/NOTES.txt` and `perf/results.jsonl`.
- Idle: zero cost. Moving drag: no measurable cost.
- Only real cost: while a dragged window is held still, the 4 px nudge runs every 80 ms (~3% of one core, only while held).
- The preview box costs quickshell ~23 ms per glide and ~43 ms per show/hide.

**Next:**
- Repeat the on/off runs.
- Decide on the held-still nudge (Chris's call). Slowing it changes the fallback timing and one unit test.
- Try `hl.is_key_down("mouse:272")` during a drag, which might replace the nudge.
- Run `snap-test live` twice on a spare floating workspace (workspace 1 is now "scrolling").
- Write the shareable-plugin list.

**Gotchas:**
- Drag detection relies on Hyprland 0.56.2 re-firing `window.active` (reason 7). Run `snap-test live` after every Hyprland update.
- Edits to `SnapPreview.qml` need `omarchy restart shell`.
- Log: `$XDG_RUNTIME_DIR/snap.log`. A `drop (Hyprland said so)` line means the normal path worked.
- Never send hundreds of `custom` events at once: Hyprland drops quickshell from its event socket, and the preview dies until `omarchy restart shell`.
