# Edge Snap

Windows-style snapping for floating windows on [Omarchy](https://omarchy.org/).

Drag a floating window to a screen edge or corner. A see-through box shows where it will land. Let go and it
snaps there. Drag it away again and it gets its old size back.

It is small on purpose: one Lua file, one shell plugin for the box and window chooser, no keys to learn, no settings window.
The drag detector and window previews do no work at rest.

![A window dragged to the screen edges and corners: a see-through box shows where it will land, and it snaps there when let go](media/demo.webp)

## What it does

Drag a window by its titlebar, or hold `SUPER` and drag it from anywhere. Let go with the pointer:

| Where | What you get |
|---|---|
| Left or right edge | That half of the screen |
| Top or bottom part of a side edge, or any corner | That quarter |
| Top edge | Fills the screen |
| Away from the edges, with a snapped window | Its old size back |

Only the pointer counts, like in Windows. A window that hangs off the screen does not snap by itself.

**Snap Assist.** Release a window at a side or corner and thumbnails of the other windows on that
workspace and monitor appear automatically. Click a thumbnail once to snap that window into the space
on the opposite side, in the same row. For example, a top-left corner snap offers the top-right quarter.
You can also use the arrow keys or Tab and press Enter. Esc or a click outside dismisses the chooser.
Full-width and centre-third snaps have no opposite side.

![Field Journal snapped left, with four window previews spaced across the other half of the desktop](media/snap-assist.png)

**Wide screens (21:9 and wider)** get thirds instead of halves. The left and right edges give a third. The bottom
edge gives the rest: its middle is the centre third, and either side of the middle is two thirds.

**Fill the space left over.** Snap a window left, drag its side to make it wider, then snap another window right:
the second one fills what is left, with the usual gap, instead of overlapping the first.

**Magnet (off until you switch it on).** A window dragged close to another window sticks to its side, on all four
sides, and to the sides of the screen. Handy for lining up a few small windows on a big screen.

Snapped windows keep your Omarchy gaps and leave room for the bar. The box takes its colour from your theme.
Choosing a tiled window in Snap Assist floats it so it fits the selected space.

## What it needs

- Omarchy 4.5 or newer (floating workspaces, shell plugins, and the Lua Hyprland config)
- Tested on Omarchy 4.5.0 with Hyprland 0.56.2. How a drag is noticed depends on how Hyprland behaves, so on a
  version that has not been tested, Edge Snap writes one line saying so to its log (see Troubleshooting).
- Nothing else to install.

## Install

1. Add the plugin:

   ```
   omarchy plugin add https://github.com/cbcarlson3/omarchy-snap --enable
   ```

2. Installing a plugin does not touch your Hyprland config, so add this one line to the end of
   `~/.config/hypr/hyprland.lua`:

   ```lua
   pcall(dofile, os.getenv("HOME") .. "/.config/omarchy/plugins/io.github.cbcarlson3.edge-snap/lua/edge-snap.lua")
   ```

   The `pcall` means a missing file can never break the rest of your config.

3. Run `hyprctl reload`.

4. Put a workspace in floating mode (`SUPER + L` cycles the layouts) and drag a window to the right edge.

If the box does not show up, run `omarchy restart shell` once.

## Remove

1. Delete the line you added to `~/.config/hypr/hyprland.lua`, then run `hyprctl reload`.
2. Run `omarchy plugin remove io.github.cbcarlson3.edge-snap`.
3. If you made a settings file, delete `~/.config/edge-snap.conf`.

## Settings

Everything works without a settings file. To change something, copy
[`settings.example.conf`](settings.example.conf) to `~/.config/edge-snap.conf`, edit the copy, and run
`hyprctl reload`. You only need to keep the lines you change.

| Setting | Default | What it does |
|---|---|---|
| `edge` | `20` | How close (pixels) the pointer must get to a screen edge |
| `corner` | `25` | How much of each edge counts as a corner, in percent. `0` = no corners |
| `top_edge` | `full` | `full` = the top edge fills the screen, `off` = it does nothing |
| `thirds` | `auto` | Thirds instead of halves: `auto` (wide screens only), `on`, `off` |
| `fill_leftover` | `on` | A window snapped beside a snapped one fills the space left over |
| `restore_size` | `on` | Dragging a snapped window away gives it its old size back |
| `assist` | `on` | Show the other windows after a side or corner snap |
| `preview` | `on` | Show the see-through box while dragging |
| `preview_opacity` | `32` | How solid the box is, in percent. `0` = just an outline |
| `magnet` | `off` | Windows stick to each other and to the screen sides (Hyprland's own edge snapping) |
| `magnet_distance` | `10` | How close (pixels) a window gets before the magnet catches it |

With `magnet = off`, Edge Snap leaves Hyprland's `general.snap` settings exactly as you have them.

## Troubleshooting

- Each drag writes a line to `$XDG_RUNTIME_DIR/edge-snap.log` (cleared when you reboot). A mistake in the
  settings file is noted there too, and the default is used for that line.
- Try a snap by hand: `hyprctl eval 'edge_snap.snap("right")'`.
- Nothing happens at all: check that the line is in `hyprland.lua` and that `hyprctl configerrors` is empty.

## Known limits

- Floating windows only. A tiled window dragged with `SUPER` goes back to its tile as usual.
- With thirds, the middle of the bottom edge snaps, so a window cannot be parked half off the bottom there.
- Fill-the-space works side to side, not up and down, and only beside a window that Edge Snap snapped.
- Not yet tried on: two screens side by side with a real second monitor, a rotated screen, or Hyprland newer than
  0.56.2. The maths for those is covered by the tests, the real hardware is not. Reports are welcome.

## Tests

Optional, for people who want to change the code.

```
tests/snap-test unit     # instant, touches nothing on screen (needs: lua)
tests/snap-test live     # real drags with a fake mouse on a throwaway window, about 2 minutes
                         # (needs: python3, kitty or foot, wtype, grim for --shots)
```

Run the live tests on a floating workspace and keep your hands off the mouse and keyboard until they finish.

## How it works

Hyprland has no "drag started" or "drag ended" event. Edge Snap leans on two things instead: Hyprland announces
the focused window again when a drag begins and when it ends, and a tiny invisible nudge of the pointer shows
whether the window is still attached to it. The full story is in the comments at the top of
[`lua/edge-snap.lua`](lua/edge-snap.lua) and in [`BUILD-LOG.md`](BUILD-LOG.md).

## Licence

[MIT](LICENSE). Made by Chris Carlson with Claude Code.
