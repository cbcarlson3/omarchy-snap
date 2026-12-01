# Handoff (2026-12-01, dell3)

**Goal:** share Edge Snap (called Window Snap until 2026-12-01) as a community plugin on the Omarchy plugin marketplace (omarchyplugins.com), in a
public MIT repo, then post a link and a short recording in Omarchy discussion #18145.

**Where things stand:** version 2.0 is built, tested, tried by hand by Chris ("feels good") and running on dell3.
- New since 1.1: thirds on wide screens, fill the space left over, a settings file
  (`~/.config/edge-snap.conf`, example in `settings.example.conf`), and the magnet (Hyprland's own
  `general.snap`, switched on by `magnet = on`).
- Renamed: plugin ID `io.github.cbcarlson3.edge-snap`, shown name "Edge Snap". The repo root is the plugin.
- Tests (2026-12-01, after the rename): `tests/snap-test unit` 241 passed, `tests/snap-test live` 23 of 23
  (magnet on). Two fill-the-space fixes that day (see `BUILD-LOG.md`).
- dell3 runs it straight from this repo (see `CLAUDE.md`). Chris's settings file has `magnet = on` (thirds back to the default).
  Old live files are in `~/.cache/edge-snap-old-2026-11-30/` (safe to delete once Chris is happy).

**Chris's decisions (2026-11-30):** add-ons as listed above; keyboard snapping not picked; leave his email in the
commit history; plugin ID as above; go public when the new version is ready.
**(2026-12-01):** defaults stay as they are: magnet `off`, thirds `auto`.

**Next:** submitted 2026-12-01 as marketplace issue #16446. Watch it for the bot's checks and the maintainer's
review (`gh issue view 16446 --repo omacom/omarchy-plugin-marketplace --comments`). After it is listed: the
comment in Omarchy discussion #18145 with the link and `~/Videos/window-snap-demo.mp4` (Chris approves the words).

**Gotchas:**
- Until the plugin is listed, do not push to `main`: both bot checks passed at commit `23ab07f` and the
  maintainer's approval is tied to that exact commit. Work on a branch and merge after it is listed.
- Drag detection relies on Hyprland 0.56.2 announcing the focused window again when a drag starts and ends.
  Run `tests/snap-test live` after every Hyprland update. Untested versions get a note in the log.
- `tests/snap-test` with no word after it runs the real drags too: always say `unit` or `live`.
- Live tests expect the default `thirds`: take `thirds = on` out of the settings file for the run, then put it back.
- Live tests need a floating workspace and about 2 minutes of hands off. Other windows on the workspace are fine,
  but with the magnet on they can catch the test window: an empty workspace is safest.
- Hyprland runs Lua 5.5: a `for` loop variable cannot be assigned to.
- A fake-mouse drag starts at the first pointer movement, so measure the grip after the drag has started.
- Edits to `SnapPreview.qml` may need `omarchy restart shell`. Log: `$XDG_RUNTIME_DIR/edge-snap.log`.
- Never send hundreds of `custom` events at once: Hyprland drops the shell from its event feed.
- The marketplace scans the README and scripts for admin-rights and download-and-run wording. Keep them out.
