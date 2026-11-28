# Roadmap
- [x] CPU tune-up: measured twice, snapping on and off. Nothing worth changing (see `perf/NOTES.txt`)
- [x] Check Super-drag on tiled workspaces: no preview box, no snap, the window tiles back as normal
- [x] Held-still nudge: left as it is (Chris, 2026-11-28; about 2.5-3% of one core, only while a dragged window is held still)

Parked (Chris, 2026-11-28: it stays his own feature on dell3 for now):
- [ ] Decide: an Omarchy shell plugin of our own, or a suggestion/PR to Omarchy upstream
- [ ] Make it shareable (list below)

## What a shareable version needs
1. **New names.** The plugin is `dhh.snap-preview` only because the user on dell3 is `dhh`. That is also the
   handle of Omarchy's author, so it would look official. Pick a name (for example `cbcarlson3.snap-preview`).
   Also rename the `chris_snap...` test hooks to one `snap` table. Files touched: `snap.lua`, the plugin folder,
   the `shell.json` entry, `snap-test`, `snap-test.lua`, `perf.py`.
2. **Install script.** Copies `snap.lua` and the plugin into place, adds the `require("hypr.snap")` line and the
   `shell.json` plugin entry only if missing, restarts the shell and reloads Hyprland. Plus an uninstall script.
3. **README.** What it does (with a short screen recording), what it needs (Omarchy 4.5 with the Lua Hyprland
   config, Hyprland 0.56.2), the settings at the top of `snap.lua`, how to run the tests, known limits.
4. **Hyprland version note.** Drag detection leans on how 0.56.2 behaves. Say so in the README, and write one
   line to the log when the running version is not one that was tested.
5. **Test on setups we don't have:** two screens, other screen scales, a rotated screen, other gap and border
   sizes, a desktop without Omarchy's titlebars.
6. **Test tools.** The tests need python3, lua, kitty or foot, wtype and grim. List them; the tests stay optional.
7. **Licence and a public repo.** MIT fits (Omarchy uses it). Going public needs Chris to say so.
