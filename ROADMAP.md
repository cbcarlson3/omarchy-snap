# Roadmap

## Done
- [x] CPU tune-up: measured twice, snapping on and off. Nothing worth changing (see `perf/NOTES.txt`)
- [x] Held-still nudge: left as it is (Chris, 2026-11-28)
- [x] Add-ons picked by Chris (2026-11-30): thirds on wide screens, fill the space left over, a settings file
      (with preview opacity), and the magnet (windows stick to each other)
- [x] New name and ID: "Window Snap", `io.github.cbcarlson3.window-snap`
- [x] Repo laid out as the plugin itself; install is `omarchy plugin add` plus one line in `hyprland.lua`
- [x] README with install and remove steps, MIT licence, settings example
- [x] Note in the log when Hyprland is a version that was not tested

## Now: share it (Chris wants it on the marketplace)
- [x] 1. Chris tried the new parts by hand on dell3 (2026-12-01): thirds, fill the space, the magnet. "Feels good."
- [ ] 2. Short recording for the README (Chris records, Claude gives pointers) and a `preview.png` in the repo
      root for the marketplace card.
- [ ] 3. Make the repo public (Chris said: when the new version is ready).
- [ ] 4. Submit to the marketplace: an issue on `omacom/omarchy-plugin-marketplace`, format in its
      `SUBMISSION.md`. Category `Desktop`, tags `hyprland, workspaces`. Chris must confirm the checklist and see
      the exact text first.
- [ ] 5. Comment with the link and recording in Omarchy discussion #18145. Chris posts or approves the words.

## Decided by Chris (2026-12-01)
- Defaults stay as they are: magnet `off`, thirds `auto` (wide screens only). He turns them on for himself.
- Thirds layout on the bottom edge is fine as built (tried on the laptop, not yet on a real wide screen).

## Later, maybe
- Test on real hardware we do not have: a second monitor, a rotated screen, an ultrawide, Hyprland 0.57.x
  (the Arch side of the Latitude has 0.57 but no Omarchy shell, so only the Lua half could be tried there).
- Fill the space up and down as well as side to side.
- Keyboard snapping (Chris passed on it for now: the other snapping plugin, omagnet, already does keys).
- Re-measure CPU with `perf/perf.py` for the 2.0 code.
