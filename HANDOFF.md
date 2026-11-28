# Handoff (2026-11-28 afternoon, dell3)

**Goal:** Windows-style window snapping on Omarchy. Later, maybe a shareable Omarchy plugin or a suggestion to Omarchy itself.

**State:** working, tested by Chris, and the testing round is finished. Nothing in the snapping code changed today.
The live copies are on dell3, and this repo holds copies of them:
- `hypr/snap.lua` goes in `~/.config/hypr/snap.lua`, loaded by `require("hypr.snap")` in `hyprland.lua`.
- `plugin/dhh.snap-preview/` goes in `~/.config/omarchy/plugins/dhh.snap-preview/`, listed in `~/.config/omarchy/shell.json` plugins.
- `bin/snap-test` goes in `~/.local/bin/snap-test`, and `hypr/snap-test.lua` sits next to `snap.lua`.

**Done today (all on spare workspace 5):**
- `snap-test unit`: 144 passed. `snap-test live`: 18 of 18, twice. Snaps land 5-8 ms after letting go.
- CPU runs repeated, on and off. They agree with last night: the only cost is the held-still nudge (`perf/NOTES.txt`).
- `hl.is_key_down` cannot replace the nudge: it only knows the keyboard, not mouse buttons.
- Super-drag of a tiled window on a tiling workspace: no box, no snap, it tiles back as normal.
- The `.bak-perf` backup copies (identical to the live files) are deleted. The `.bak-review` ones (the old
  code from before the rewrite, not in git) are still there.

**Decided (Chris, 2026-11-28):** the held-still nudge stays as it is, and the feature stays his own on dell3 for now.

**Next:** nothing owed. If he wants to share it later, the list is in `ROADMAP.md`.

**Gotchas:**
- Drag detection relies on Hyprland 0.56.2 re-firing `window.active` (reason 7). Run `snap-test live` after every Hyprland update.
- `snap-test live` needs a floating workspace. On a spare one: `hyprctl eval 'o.workspace_mode({ workspace = "5", mode = "floating" })'`,
  and `mode = "dwindle"` to put it back. `perf.py` does this itself (`SPARE=5`).
- A tiled window being Super-dragged reports itself as floating. snap.lua ignores it only because Hyprland
  animates its size as it lifts out of the tiling. If its lifted-out size ever equals its tile size exactly, a
  preview box could show; letting go still does nothing (logged as `drag given up`).
- Edits to `SnapPreview.qml` need `omarchy restart shell`.
- Log: `$XDG_RUNTIME_DIR/snap.log`. A `drop (Hyprland said so)` line means the normal path worked.
- Never send hundreds of `custom` events at once: Hyprland drops quickshell from its event socket, and the preview dies until `omarchy restart shell`.
