import QtQuick
import Quickshell

PopupWindow {
  id: card
  property var anchorItem: null
  property var owner: null
  property var bar: null
  property bool open: false
  property int padding: 8
  property real contentWidth: 200
  property real contentHeight: 120
  default property alias contentData: inner.data

  visible: open && anchorItem !== null
  implicitWidth: contentWidth + padding * 2
  implicitHeight: contentHeight + padding * 2
  color: "transparent"

  anchor.item: anchorItem
  anchor.edges: Edges.Bottom
  anchor.gravity: Edges.Bottom

  Rectangle {
    anchors.fill: parent
    radius: 10
    color: "#1e1e2e"
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.14)

    Item {
      id: inner
      anchors.fill: parent
      anchors.margins: card.padding
    }
  }
}
