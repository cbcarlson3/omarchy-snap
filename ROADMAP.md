# Roadmap

## Done
- [x] CPU tune-up: measured twice, snapping on and off. Nothing worth changing (see `perf/NOTES.txt`)
- [x] Held-still nudge: left as it is (Chris, 2026-11-28)
- [x] Add-ons picked by Chris (2026-11-30): thirds on wide screens, fill the space left over, a settings file
      (with preview opacity), and the magnet (windows stick to each other)
- [x] New name and ID: "Edge Snap", `io.github.cbcarlson3.edge-snap`
- [x] Repo laid out as the plugin itself; install is `omarchy plugin add` plus one line in `hyprland.lua`
- [x] README with install and remove steps, MIT licence, settings example
- [x] Note in the log when Hyprland is a version that was not tested

## Now: share it (Chris wants it on the marketplace)
- [x] 1. Chris tried the new parts by hand on dell3 (2026-12-01): thirds, fill the space, the magnet. "Feels good."
- [x] 2. Recording in the README (`media/demo.webp`, Chris's take of 2026-12-01, trimmed to 18 s) and
      `preview.png` in the repo root for the marketplace card (a frame from it). The magnet is not in the
      recording (hard to show on a laptop): the README text covers it.
- [x] 3. Repo is public (2026-12-01), `main` up to date.
- [x] 3b. Renamed to Edge Snap (2026-12-01): "Window Snap" was already a listed plugin by someone else.
- [x] 4. Submitted to the marketplace 2026-12-01: issue #16446 on `omacom/omarchy-plugin-marketplace`
      (category Desktop, tags hyprland, workspaces). Chris confirmed the five checklist lines and the text.
- [ ] 4b. Watch that issue: the bot's checks, then a maintainer's review. Fix what they ask for in this repo,
      then edit the issue to run the checks again (never open a second one).
- [ ] 5. After it is listed: post the comment below in Omarchy discussion #18145
      (`omacom/omarchy`), with the marketplace link added under the repo link. Chris approved these words on
      2026-12-01 and wants to wait for the listing. The clip `~/Videos/window-snap-demo.mp4` (dell3) can only be
      attached by dragging it into the comment box in a browser.

> I wanted the same thing on my laptop, so I built it as a plugin: **Edge Snap**. Drag a floating window to a
> screen edge or corner, a see-through box shows where it will land, and it snaps there. Drag it away and it gets
> its old size back. It also does thirds on wide screens, fills the space beside a window you've resized, and has
> an optional magnet so windows stick to each other.
>
> It's one Lua file plus a small shell plugin for the box, and nothing runs unless you're dragging a window.
> Install is `omarchy plugin add` plus one line in `hyprland.lua`.
>
> Repo: https://github.com/cbcarlson3/omarchy-snap
>
> Tested on Omarchy 4.5 / Hyprland 0.56.2. Feedback welcome, especially from anyone with an ultrawide or a second
> monitor, since I can only test on a laptop.

## Decided by Chris (2026-12-01)
- Defaults stay as they are: magnet `off`, thirds `auto` (wide screens only). He turns them on for himself.
- Thirds layout on the bottom edge is fine as built (tried on the laptop, not yet on a real wide screen).

## Later, maybe
- Test on real hardware we do not have: a second monitor, a rotated screen, an ultrawide, Hyprland 0.57.x
  (the Arch side of the Latitude has 0.57 but no Omarchy shell, so only the Lua half could be tried there).
- Fill the space up and down as well as side to side.
- Keyboard snapping (Chris passed on it for now: the other snapping plugin, omagnet, already does keys).
- Re-measure CPU with `perf/perf.py` for the 2.0 code.
