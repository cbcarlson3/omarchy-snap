# omarchy-snap rules (Window Snap)
- This repo IS the plugin folder: the repo root is what `omarchy plugin add` clones. Keep `manifest.json`,
  `README.md` and `LICENSE` in the root.
- On dell3 the live plugin folder (`~/.config/omarchy/plugins/io.github.cbcarlson3.window-snap`) is a link to this
  repo, and `~/.local/bin/snap-test` is a link to `tests/snap-test`. So an edit here is live after `hyprctl reload`
  (Lua) or `omarchy restart shell` (QML). The branch you have checked out is the one running.
- Before committing: `tests/snap-test unit` passes, and `tests/snap-test live` passes when the snapping logic changed.
  Run the live tests once with `magnet = off` and once with `magnet = on` when the drag code changed.
- Live tests take over the pointer for about 2 minutes: ask Chris for hands-off time first. They use throwaway
  windows only. Never drag Chris's own windows.
- Never edit /usr/share/omarchy or /usr/lib.
- The repo is public (or about to be): no private details in any file or commit message. Keep the README free of
  anything that needs admin rights or downloads code; the marketplace scans for that.
- A new setting goes in three places: the `set` table in `lua/window-snap.lua`, `settings.example.conf`, and the
  README table. Add a unit test for it.
