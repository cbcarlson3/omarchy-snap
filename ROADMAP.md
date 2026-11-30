# Roadmap
- [x] CPU tune-up: measured twice, snapping on and off. Nothing worth changing (see `perf/NOTES.txt`)
- [x] Check Super-drag on tiled workspaces: no preview box, no snap, the window tiles back as normal
- [x] Held-still nudge: left as it is (Chris, 2026-11-28; about 2.5-3% of one core, only while a dragged window is held still)

## Now: share it as a marketplace plugin (Chris picked this 2026-11-30)
Not a pull request to Omarchy: five snapping ones were already waiting there unread (see `HANDOFF.md`).
- [ ] 0. Go over with Chris what else to add before posting. Keep it super simple; he picks.
- [ ] 1. New names (item 1 below): "Window Snap" (Chris, 2026-11-30). Confirm the exact plugin id.
- [ ] 2. Install and uninstall scripts (item 2)
- [ ] 3. README with a short recording (Chris records, Claude gives pointers), MIT licence, and the manifest the marketplace needs (items 3, 6, 7).
      Read `SUBMISSION.md` and `SECURITY.md` in `omacom/omarchy-plugin-marketplace` first.
- [ ] 4. Retest on newer Hyprland (0.57.x) and add the version note (item 4). Item 5 as far as we can.
- [ ] 5. Make the repo public. Needs Chris's OK at the time.
- [ ] 6. Submit through the marketplace form (omarchyplugins.com). Needs Chris's OK.
- [ ] 7. Comment with the link and recording in Omarchy discussion #18145. Chris posts or approves the words.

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
