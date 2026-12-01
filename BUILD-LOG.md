# Build log

## 2026-11-27 to 11-28: Windows-style window snapping for Omarchy (dell3)
- **Built:** drag a floating window by its titlebar, or anywhere while holding Super:
  - to the left or right edge for half the screen, to a corner for a quarter, to the top for full screen;
  - a see-through preview box in the theme's accent colour shows where it will land;
  - it snaps the moment you let go;
  - dragging a snapped window away gives it back its old size.

  The snapping lives in Hyprland's Lua config (`snap.lua`), and the preview box is an Omarchy shell plugin (`dhh.snap-preview`).
- **Broke:** the titlebar drags never showed up at all. Cause: Omarchy's titlebar plugin swallows mouse
  button presses, so Hyprland's normal "button pressed / let go" hooks never fire for titlebar drags.
  First fix: watch whether the window moves together with the pointer.
- **Broke:** snapping silently did nothing. Cause: a text-formatting call crashed on decimal cursor
  positions, so the code after it never ran. Fix: round first, and wrap each step so one error can't stop the rest.
  Lesson: write a log file from day one. It found this in one look.
- **Broke:** the window landed with its titlebar hidden under the top bar. Fix: allow for the 30 px titlebar.
- **Broke (found in real use):**
  - The preview showed far from the right edge. Cause: a rule also counted a window hanging off the edge.
  - The window flashed mid-drag. Cause: when you drag slowly, Hyprland moves the window in whole-pixel steps, so the
    window seemed to "stop following" and the code thought you had let go.
  - It only snapped after you moved the mouse again. Cause: no "let go" signal, so it waited for the pointer to move on.
  - A helper that read the touchpad directly would have fixed this, but it needed a system permission rule.
- **Fix (Fable review, highest effort):**
  - Hyprland quietly re-announces the focused window when a drag starts and when it ends. The code
    listens for that, then double-checks by nudging the pointer 4 px and back before the screen redraws: if
    the window follows, you're still dragging.
  - Zones now go by the pointer only, like Windows.
  - Remembered sizes survive a settings reload.
  - No helper, no permission rule, and nothing running while you're not dragging.
- **Tests:**
  - `snap-test unit` checks 144 cases against a pretend Hyprland.
  - `snap-test live` moves a fake mouse through Hyprland's real drag code on a throwaway window (18 drags,
    all 7 zones, slow drags, flicks, pauses, Super-drag).
  - Chris tested it by hand and called it perfect.
- **Learned:**
  - Test with the real thing. Fake drags that skipped Hyprland's own drag code passed while real drags failed.
  - The fake-mouse test caught two mistakes the simulated one missed.
  - Ask a fresh reviewer when stuck. It found a signal I hadn't thought to look for.

## 2026-11-28 (late): measuring CPU use
- **Measured:** Hyprland and shell CPU with snapping on vs off (`perf/perf.py`).
  - Idle and moving drags: no measurable cost.
  - The one real cost is the "are you still holding?" pointer nudge while a dragged window sits still (~3% of one core, only then).
- **Broke:** a stress test sent 2000 preview events at once, and Hyprland cut the shell off its event feed, so the preview box vanished until a shell restart. Real use sends only a few a second.
- **Learned:** measure before tuning. Most of the cost of each check is the compositor waking up, not our code.

## 2026-11-28 (afternoon): final test round
- **Tested (on spare workspace 5, hands off):** the 144 pretend-Hyprland cases, then the 18 real drags twice.
  All passed, and a window snaps 5-8 ms after the button is let go.
- **Measured again:** CPU with snapping on and off. Both pairs of runs agree: nothing at idle, nothing
  measurable while moving, and about 2.5-3% of one core only while a dragged window is held still.
- **Tried:** asking Hyprland "is the mouse button down?" (`hl.is_key_down`) to replace the pointer nudge.
  It only answers for keyboard keys, so the nudge stays.
- **Checked:** Super-dragging a tiled window on a tiling workspace. No preview box and no snap. A trace
  showed why: Hyprland briefly calls that window "floating" and animates its size as it lifts out, and the
  code reads a changing size as "being resized, not moved".
- **Learned:**
  - A repeat run is cheap and turns "one number" into "a number I trust".
  - A measuring script found something unrelated: another program was starting about 350 processes a second.
  - Know why a thing works, not just that it works. The tiled-drag case passes because of an animation.

## 2026-11-30: Window Snap 2.0, made ready to share
- **Why:** Chris wants to share it as a community plugin. A pull request to Omarchy itself was a long queue, so
  it goes on the plugin marketplace instead.
- **Built:**
  - **Thirds on wide screens.** On a 21:9 or wider screen the side edges give thirds. The bottom edge gives the
    centre third and the two-thirds pieces. Ordinary screens work exactly as before.
  - **Fill the space left over.** Snap a window left, make it wider, snap another right: the second fills what is left.
  - **Magnet.** Windows stick to each other on all four sides. This turned out to be a switch Hyprland already
    has (`general.snap`), so it cost a few lines instead of a new feature.
  - **A settings file** (`~/.config/window-snap.conf`): ten plain `name = value` lines, all optional. A typo is
    noted in the log and the default is used, so a bad file can never stop the snapping.
  - **Repacked as a real plugin:** the repo root is the plugin, so `omarchy plugin add <repo address>` installs it.
    New name and ID (the old one, `dhh.snap-preview`, looked like it came from Omarchy's author). README, MIT licence.
- **Broke:** the new Lua file would not load. Cause: Hyprland runs Lua 5.5, where the variable of a `for` loop
  cannot be changed. Found in seconds because the unit tests load the real file.
- **Broke (in the test tool, not the product):**
  - A test window came out 1 px too wide when the tool resized it. Same cause as an old product bug: Hyprland
    resizes around the middle and rounds each side on its own. The tool now moves, resizes, moves, like the product.
  - The magnet test missed by 12 px. Cause: a drag starts at the first pointer movement, so with a fast fake mouse
    the "grip" is one step away from where the button went down. The test now measures the grip after the drag starts.
- **Tests:** 236 unit checks (was 144). 23 real drags (was 18): thirds, fill-the-space and the magnet are new.
  All 23 pass with the magnet on. With the magnet off, 21 of 22 passed and the one miss was the test tool glitch
  above, fixed and re-run for the thirds tests; the full magnet-off set was not re-run after that last fix.
- **Learned:**
  - Look for what the platform already does before building it. The magnet was already in Hyprland.
  - A "wrong" number in a test is worth chasing. The 12 px looked like a product bug and was the test's own doing,
    but I only knew that after measuring the grip 25 times a second.
  - One zone check costs about 3 millionths of a second, so the new rules add nothing you could measure.

## 2026-12-01: a full-screen window hid the real neighbour
- **Why:** the full real-drag run with the magnet off was still owed from the day before.
- **Broke:** "fill the space left over" failed: the second window took the usual half and overlapped the widened one.
- **Cause:** a terminal snapped to fill the screen was on the same workspace. The code looks for a snapped
  window "at the other side". A full-screen window touches both sides, so it counted, looked like it took the
  whole screen, and the code gave up on filling. Earlier runs had no full-screen window in the way.
- **Fix:** a snapped window that touches both sides is not a neighbour. Two new unit checks (238 in all).
- **Tests:** real drags, with the full-screen terminal left in place: magnet off 22 passed and the magnet test
  skipped; magnet on 23 of 23.
- **Also tripped over:** `tests/snap-test` with no word after it runs everything, real drags included. And the
  real-drag tests expect the default `thirds`: with `thirds = on` in the settings file 12 of them fail.
- **Learned:**
  - A messy real desktop finds what a tidy test workspace cannot. The bug only showed because a real window
    was sitting where the tests never put one.
  - Write the failing check first. It failed for the reason I expected, so I knew the fix fixed that and not
    something next to it.
- **Broke again, same day (Chris spotted it):** the left edge gave two thirds, the right edge a half. Cause: a
  window snapped to a third while `thirds = on`, still there after thirds were switched off. Fill-the-space took
  it for a window stretched by hand and filled up to it. It only showed once the fix above let fill-the-space
  see past the full-screen window. **Fix:** a neighbour at any usual width (half, third, two thirds) is never
  "stretched by hand", whatever `thirds` says now. One new unit check (239). Real drags 23 of 23, magnet on.
- **Learned:** fixing one bug can uncover the next one it was hiding. Try the thing by hand again after a fix.

## 2026-12-01: public, and renamed to Edge Snap
- **Done:** recording and card picture added, repo made public, `main` brought up to date.
- **Found before submitting:** a plugin called "Window Snap" is already on the marketplace (it snaps a window's
  size while you resize it). Two cards with one name would confuse people, and the marketplace ID is permanent
  once listed, so the rename had to come first. Chris picked **Edge Snap**.
- **Renamed:** ID `io.github.cbcarlson3.edge-snap`, `lua/edge-snap.lua`, settings file `~/.config/edge-snap.conf`,
  log `edge-snap.log`. Older entries in this log keep the old name: that is what it was called then.
- **Also found by reading a turned-down submission:** a reviewer rejected a similar plugin over how it wrote its
  state files. Ours wrote to `/tmp` if `XDG_RUNTIME_DIR` was missing. It now uses the user's own cache folder.
- **Learned:**
  - Look at what is already on the shelf before you print the label. Five minutes of searching the marketplace
    saved a rename after listing, which the permanent ID would have made impossible.
  - Other people's rejections are free review notes.
