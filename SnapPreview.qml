import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons

// Window Snap: the see-through box that shows where a dragged window will snap.
// lua/window-snap.lua sends the box as Hyprland "custom" events. They arrive in
// order and start no program:
//   window-snap show <x> <y> <w> <h> <opacity>   (logical screen pixels; opacity 0-100)
//   window-snap hide
// The same two also work by hand, for testing:
//   omarchy-shell window-snap show 10 36 753 818 32
//   omarchy-shell window-snap hide
Item {
  id: root

  property var shell: null
  property bool shown: false
  // True when the box was already up: only then does it glide to a new place.
  // A box that is just appearing starts where it belongs.
  property bool glide: false
  property real boxX: 0
  property real boxY: 0
  property real boxW: 0
  property real boxH: 0
  // How solid the inside of the box is, 0 to 1 (the preview_opacity setting).
  property real fill: 0.32

  // The numbers come in as text from outside: anything odd counts as 0.
  function number(text) {
    var n = Number(text)
    return isFinite(n) ? Math.max(-100000, Math.min(100000, n)) : 0
  }

  function show(x, y, w, h, opacity) {
    var width = Math.max(0, number(w))
    var height = Math.max(0, number(h))
    if (width <= 0 || height <= 0) {
      hide()
      return
    }
    glide = shown
    boxX = number(x)
    boxY = number(y)
    boxW = width
    boxH = height
    if (opacity !== undefined && opacity !== "") fill = Math.max(0, Math.min(100, number(opacity))) / 100
    shown = true
    failsafe.restart()
  }

  function hide() {
    shown = false
    failsafe.stop()
  }

  // window-snap.lua repeats "show" about once a second while the box is up. If it goes
  // quiet (Hyprland reloaded in the middle of a drag, say), take the box down.
  Timer {
    id: failsafe
    interval: 3000
    onTriggered: root.shown = false
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (!event || String(event.name) !== "custom") return
      var parts = String(event.data).split(" ")
      if (parts[0] !== "window-snap") return
      if (parts[1] === "show" && parts.length >= 6) root.show(parts[2], parts[3], parts[4], parts[5], parts[6])
      else if (parts[1] === "hide") root.hide()
    }
  }

  ShellIpc {
    target: "window-snap"

    function show(x: string, y: string, w: string, h: string, opacity: string): void {
      root.show(x, y, w, h, opacity)
    }

    function hide(): void {
      root.hide()
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData

      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      // Only on the screen the box is on. Stay up through the fade-out, then
      // get out of the way entirely.
      visible: box.active || box.opacity > 0

      WlrLayershell.namespace: "window-snap-preview"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      // Never take clicks: the drag has to keep going underneath.
      mask: Region {}

      readonly property bool onThisScreen: root.boxX >= modelData.x && root.boxX < modelData.x + modelData.width
                                           && root.boxY >= modelData.y && root.boxY < modelData.y + modelData.height

      Rectangle {
        id: box
        readonly property bool active: root.shown && panel.onThisScreen

        x: root.boxX - panel.modelData.x
        y: root.boxY - panel.modelData.y
        width: root.boxW
        height: root.boxH
        radius: Style.cornerRadius
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, root.fill)
        border.width: 2
        border.color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.85)

        opacity: active ? 1 : 0
        scale: active ? 1 : 0.97

        Behavior on opacity { NumberAnimation { duration: Style.duration(box.active ? 160 : 110); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
        Behavior on x { enabled: root.glide; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on y { enabled: root.glide; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on width { enabled: root.glide; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        Behavior on height { enabled: root.glide; NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      }
    }
  }
}
