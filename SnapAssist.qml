import QtQuick 6.11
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
      if (parts.length !== 8 || listToken !== key) return
      const box = parts.slice(4).map(Number)
      if (!box.every(n => Number.isSafeInteger(n) && Math.abs(n) <= 100000)
          || box[2] <= 0 || box[3] <= 0) return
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


  Rectangle {
    id: surface
    anchors.fill: parent
    color: Commons.Color.menu.background
    radius: Style.cornerRadius
    border.width: 1
    border.color: Commons.Color.menu.border
    opacity: panel.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(panel.open ? 150 : 110); easing.type: Easing.OutCubic } }

    MouseArea { anchors.fill: parent; onClicked: panel.dismiss() }

    GridView {
      id: tiles
      readonly property int columns: count <= 2 ? 1 : Math.max(1, Math.min(count, Math.floor(width / Style.space(220))))
      readonly property real tileHeight: Math.min(Style.space(185), Math.max(1, surface.height - 2 * Style.space(12)))
      anchors.centerIn: parent
      width: Math.max(1, parent.width - 2 * Style.space(12))
      height: Math.max(1, Math.min(parent.height - 2 * Style.space(12), Math.ceil(count / columns) * tileHeight))
      cellWidth: width / columns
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

        Rectangle {
          id: card
          anchors.centerIn: parent
          width: Math.min(parent.width - 2 * Style.space(4), Style.space(350))
          height: parent.height - 2 * Style.space(4)
          radius: Style.cornerRadius
          color: Commons.Color.popups.background
          border.color: tiles.currentIndex === tile.index ? Commons.Color.accent : Commons.Color.popups.border
          border.width: tiles.currentIndex === tile.index ? 2 : 1
          Item {
            id: picture
            anchors { top: parent.top; bottom: label.top; left: parent.left; right: parent.right; margins: Style.space(8) }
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
              width: implicitWidth
              height: implicitHeight
              constraintSize: Qt.size(picture.width, picture.height)
              property bool stoppedCapture: false
              onStopped: stoppedCapture = true
              captureSource: stoppedCapture ? null : tile.handle
              live: false
              paintCursor: false
            }
          }
          Text {
            id: label
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Style.space(8) }
            textFormat: Text.PlainText
            text: tile.label
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            color: Commons.Color.popups.text
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            maximumLineCount: 1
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
