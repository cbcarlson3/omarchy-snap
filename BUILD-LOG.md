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
