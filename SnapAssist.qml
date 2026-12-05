import QtQuick 6.11
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

PanelWindow {
  id: panel

  property string token: ""
  property string listToken: ""
  property var addresses: []
  property string output: ""
  property bool useWallpaper: false
  property rect slot: Qt.rect(0, 0, 1, 1)
  readonly property bool open: token !== ""
  readonly property var outputScreen: Quickshell.screens.find(s => s.name === output) || null
  // Preserve Lua's focus-history order. Keep titles and app ids on the QML side.
  readonly property var windows: {
    if (!open && !visible) return []
    const byAddress = new Map()
    for (const win of Hyprland.toplevels.values)
      byAddress.set(String(win.address).replace(/^0x/, ""), win)
    return addresses.map(a => byAddress.get(a.slice(2))).filter(w => w)
  }

  function receive(parts) {
    const key = parts[2] || ""
    if (!/^[0-9a-f]{16}$/.test(key)) return
    switch (parts[1]) {
    case "assist-list":
      if (parts.length !== 4) return
      const batch = parts[3].split(",")
      if (batch.length > 32 || !batch.every(a => /^0x[0-9a-f]{1,16}$/.test(a))) return
      addresses = (listToken === key ? addresses : []).concat(batch)
      listToken = key
      break
    case "assist-open":
      if (listToken !== key || !(parts.length === 8 || (parts.length === 9 && parts[8] === "wallpaper"))) return
      const box = parts.slice(4, 8).map(Number)
      if (!box.every(n => Number.isSafeInteger(n) && Math.abs(n) <= 100000)
          || box[2] <= 0 || box[3] <= 0) return
      useWallpaper = parts[8] === "wallpaper"
      output = parts[3]
      slot = Qt.rect(box[0], box[1], box[2], box[3])
      focusPrime.restart()
      token = key
      tiles.currentIndex = 0
      Qt.callLater(function() {
        if (panel.token !== key) return
        if (!panel.outputScreen || !panel.windows.length) panel.dismiss()
        else tiles.forceActiveFocus()
      })
      break
    case "assist-close":
      if (token === key) token = ""
      break
    }
  }

  function dismiss() {
    if (!open) return
    const key = token
    token = ""
    Hyprland.dispatch("function() edge_snap.cancel('" + key + "') end")
  }

  function pick(index) {
    const win = windows[index]
    if (!open || !win) return
    const address = "0x" + String(win.address).replace(/^0x/, "")
    if (!/^0x[0-9a-f]{1,16}$/.test(address) || !addresses.includes(address)) return
    const key = token
    token = ""
    Hyprland.dispatch("function() edge_snap.pick('" + key + "','" + address + "') end")
  }

  onWindowsChanged: {
    if (open && windows.length === 0) {
      const key = token
      Qt.callLater(function() { if (panel.token === key && !panel.windows.length) panel.dismiss() })
    }
  }

  screen: outputScreen
  anchors { left: true; top: true }
  margins.left: outputScreen ? slot.x - outputScreen.x : 0
  margins.top: outputScreen ? slot.y - outputScreen.y : 0
  implicitWidth: slot.width
  implicitHeight: slot.height
  visible: outputScreen !== null && (open || surface.opacity > 0)
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "edge-snap-assist"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: !open ? WlrKeyboardFocus.None
    : focusPrime.running ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
  Timer { id: focusPrime; interval: 75 }
  mask: Region { width: panel.open ? panel.width : 0; height: panel.open ? panel.height : 0 }

  Item {
    id: surface
    anchors.fill: parent
    clip: true
    opacity: panel.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(panel.open ? 150 : 110); easing.type: Easing.OutCubic } }

    // Without compositor blur, sample the corresponding part of the Omarchy
    // wallpaper so full-sized apps do not show up between their thumbnails.
    Image {
      x: -panel.margins.left
      y: -panel.margins.top
      width: panel.outputScreen?.width ?? 0
      height: panel.outputScreen?.height ?? 0
      source: panel.visible && panel.useWallpaper
        ? Commons.Util.fileUrl(Quickshell.env("HOME") + "/.local/state/omarchy/current/background") : ""
      sourceSize.width: 48
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: false
    }
    Rectangle { anchors.fill: parent; color: Qt.alpha(Commons.Color.accent, 0.08) }
    MouseArea { anchors.fill: parent; onClicked: panel.dismiss() }

    GridView {
      id: tiles
      readonly property real gutter: Style.space(28)
      readonly property int preferredColumns: Math.max(1, Math.ceil(Math.sqrt(count)))
      readonly property int columns: Math.max(1, Math.min(preferredColumns,
        Math.floor(width / Style.space(225))))
      readonly property real tileHeight: Math.max(1, Math.min(surface.height,
        Style.space(330), cellWidth * 0.8 + gutter))
      anchors.centerIn: parent
      width: Math.max(1, Math.min(parent.width - Math.min(gutter, parent.width / 8),
        preferredColumns * Style.space(390)))
      height: Math.max(1, Math.min(parent.height, Math.ceil(count / columns) * tileHeight))
      cellWidth: Math.max(1, Math.floor(width / columns))
      cellHeight: tileHeight
      clip: true
      focus: true
      model: panel.windows
      boundsBehavior: Flickable.StopAtBounds
      keyNavigationWraps: true
      Keys.onEscapePressed: panel.dismiss()
      Keys.onReturnPressed: panel.pick(currentIndex)
      Keys.onEnterPressed: panel.pick(currentIndex)
      Keys.onTabPressed: currentIndex = (currentIndex + 1) % Math.max(1, count)
      Keys.onBacktabPressed: currentIndex = (currentIndex - 1 + count) % Math.max(1, count)
      Keys.onLeftPressed: moveCurrentIndexLeft()
      Keys.onRightPressed: moveCurrentIndexRight()
      Keys.onUpPressed: moveCurrentIndexUp()
      Keys.onDownPressed: moveCurrentIndexDown()

      // The flickable accepts clicks before they reach the surface behind it.
      MouseArea {
        parent: tiles.contentItem
        z: -1
        y: tiles.originY
        width: tiles.width
        height: Math.max(tiles.height, tiles.contentHeight)
        onClicked: panel.dismiss()
      }

      delegate: Item {
        id: tile
        required property var modelData
        required property int index
        width: tiles.cellWidth
        height: tiles.cellHeight
        readonly property var handle: ToplevelManager.toplevels.values.includes(modelData.wayland) ? modelData.wayland : null
        readonly property string appId: handle ? handle.appId : (modelData.lastIpcObject?.class || "")
        readonly property string label: modelData.title || appId
        Accessible.role: Accessible.Button
        Accessible.name: tile.label
        Accessible.onPressAction: panel.pick(index)

        readonly property bool selected: tiles.currentIndex === index
        readonly property real maxWidth: Math.max(1, width - tiles.gutter)
        readonly property real maxHeight: Math.max(1, height - tiles.gutter - caption.height - Style.space(6))
        readonly property real aspect: capture.sourceSize.height > 0 && capture.sourceSize.width > 0
          ? capture.sourceSize.width / capture.sourceSize.height : 1.6

        Item {
          id: card
          anchors.centerIn: parent
          // Fit the image first, then add its border. Even a very thin window
          // has its full preview area inside the frame.
          readonly property real inset: Math.min(Style.space(3), tile.maxWidth / 4, tile.maxHeight / 4)
          readonly property real previewWidth: Math.min(tile.maxWidth - 2 * inset,
            (tile.maxHeight - 2 * inset) * tile.aspect)
          width: previewWidth + 2 * inset
          height: frame.height + Style.space(6) + caption.height

          RectangularShadow {
            anchors.fill: frame
            radius: frame.radius
            blur: Style.space(tile.selected ? 18 : 10)
            spread: Style.space(tile.selected ? 2 : 1)
            color: Qt.alpha(Commons.Color.accent, tile.selected ? 0.78 : 0.35)
          }
          Rectangle {
            id: frame
            width: parent.width
            height: card.previewWidth / tile.aspect + 2 * card.inset
            radius: Style.space(5)
            color: Commons.Color.popups.background
            border.color: Qt.alpha(Commons.Color.accent, tile.selected ? 1 : 0.65)
            border.width: tile.selected ? 2 : 1

            Image {
              anchors.centerIn: parent
              width: Math.min(Style.space(48), parent.width, parent.height)
              height: width
              source: Quickshell.iconPath(DesktopEntries.heuristicLookup(tile.appId)?.icon || "application-x-executable")
              visible: !capture.hasContent
            }
            ScreencopyView {
              id: capture
              anchors.centerIn: parent
              width: card.previewWidth
              height: width / tile.aspect
              constraintSize: Qt.size(tile.maxWidth, tile.maxHeight)
              property bool stoppedCapture: false
              onStopped: stoppedCapture = true
              captureSource: stoppedCapture ? null : tile.handle
              live: false
              paintCursor: false
            }
          }
          Rectangle {
            id: caption
            anchors.top: frame.bottom
            anchors.topMargin: Style.space(6)
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(card.width, label.implicitWidth + 2 * Style.space(9))
            height: label.implicitHeight + 2 * Style.space(3)
            radius: height / 2
            color: Qt.alpha(Commons.Color.popups.background, 0.91)

            Text {
              id: label
              anchors.fill: parent
              anchors.leftMargin: Style.space(9)
              anchors.rightMargin: Style.space(9)
              textFormat: Text.PlainText
              text: tile.label
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              color: Commons.Color.popups.text
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              elide: Text.ElideRight
              maximumLineCount: 1
            }
          }
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            onEntered: tiles.currentIndex = tile.index
            onClicked: panel.pick(tile.index)
          }
        }
      }
    }
  }
}
