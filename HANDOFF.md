# Handoff (2026-11-28, dell3)

**Goal:** Windows-style window snapping on Omarchy. Later, maybe a shareable Omarchy plugin or a suggestion to Omarchy itself.

**State:** working, tested by Chris. The live copies are on dell3, and this repo holds copies of them:
- `hypr/snap.lua` goes in `~/.config/hypr/snap.lua`, loaded by `require("hypr.snap")` in `hyprland.lua`.
- `plugin/dhh.snap-preview/` goes in `~/.config/omarchy/plugins/dhh.snap-preview/`, listed in `~/.config/omarchy/shell.json` plugins.
- `bin/snap-test` goes in `~/.local/bin/snap-test`, and `hypr/snap-test.lua` sits next to `snap.lua`.

**In progress:** a Fable review (xhigh) is cutting CPU use and listing what's needed to ship it as a plugin.

**Next:** copy in the tuned files, then look at packaging (see ROADMAP.md).

**Gotchas:**
- Drag detection relies on Hyprland 0.56.2 re-firing `window.active` (reason 7). Run `snap-test live` after every Hyprland update.
- Edits to `SnapPreview.qml` need `omarchy restart shell`.
- Log: `$XDG_RUNTIME_DIR/snap.log`. A `drop (Hyprland said so)` line means the normal path worked.
