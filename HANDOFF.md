# Handoff (2026-12-01, dell3)

**Goal:** share Window Snap as a community plugin on the Omarchy plugin marketplace (omarchyplugins.com), in a
public MIT repo, then post a link and a short recording in Omarchy discussion #18145.

**Where things stand:** version 2.0 is built, tested, tried by hand by Chris ("feels good") and running on dell3.
- New since 1.1: thirds on wide screens, fill the space left over, a settings file
  (`~/.config/window-snap.conf`, example in `settings.example.conf`), and the magnet (Hyprland's own
  `general.snap`, switched on by `magnet = on`).
- Renamed: plugin ID `io.github.cbcarlson3.window-snap`, shown name "Window Snap". The repo root is the plugin.
- Tests (2026-12-01): `tests/snap-test unit` 238 passed. `tests/snap-test live` 23 of 23 with the magnet on;
  with it off 22 passed and the magnet test skipped. Fixed that day: a full-screen snapped window hid the
  real neighbour from fill-the-space.
- dell3 runs it straight from this repo (see `CLAUDE.md`). Chris's settings file has `magnet = on` and, for
  trying it out, `thirds = on` (ask him whether to keep it).
  Old live files are in `~/.cache/window-snap-old-2026-11-30/` (safe to delete once Chris is happy).

**Chris's decisions (2026-11-30):** add-ons as listed above; keyboard snapping not picked; leave his email in the
commit history; plugin ID as above; go public when the new version is ready.
**(2026-12-01):** defaults stay as they are: magnet `off`, thirds `auto`.

**Next:** see "Now" in `ROADMAP.md`. Chris records a short clip (Alt + Print Screen), Claude trims it for the
README and pulls a frame for `preview.png`. Then the repo goes public, then the
marketplace issue (needs his OK and his confirmation of the checklist in the marketplace's `SUBMISSION.md`).

**Gotchas:**
- Drag detection relies on Hyprland 0.56.2 announcing the focused window again when a drag starts and ends.
  Run `tests/snap-test live` after every Hyprland update. Untested versions get a note in the log.
- `tests/snap-test` with no word after it runs the real drags too: always say `unit` or `live`.
- Live tests expect the default `thirds`: take `thirds = on` out of the settings file for the run, then put it back.
- Live tests need a floating workspace and about 2 minutes of hands off. Other windows on the workspace are fine,
  but with the magnet on they can catch the test window: an empty workspace is safest.
- Hyprland runs Lua 5.5: a `for` loop variable cannot be assigned to.
- A fake-mouse drag starts at the first pointer movement, so measure the grip after the drag has started.
- Edits to `SnapPreview.qml` may need `omarchy restart shell`. Log: `$XDG_RUNTIME_DIR/window-snap.log`.
- Never send hundreds of `custom` events at once: Hyprland drops the shell from its event feed.
- The marketplace scans the README and scripts for admin-rights and download-and-run wording. Keep them out.
