pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io

Item {
  id: root

  required property var frameConfig
  property int borderThickness: frameConfig.borderThickness
  property color notchColor: frameConfig.activeBorderColor
  property color textColor: frameConfig.activeTextColor
  property color mutedColor: frameConfig.mutedColor
  property bool hasOpenApps: false
  property alias card: card
  property alias wakeZone: wakeZone

  readonly property int cardWidth: 260
  readonly property int cardHeight: 284
  property bool expanded: false
  property int cpuTemperature: -1
  property int gpuTemperature: -1
  readonly property string thermalScript: decodeURIComponent(Qt.resolvedUrl("../bin/lumania-thermal").toString().replace(/^file:\/\//, ""))

  function refresh() {
    if (!thermalProcess.running) thermalProcess.running = true
  }

  function heatColor(value) {
    if (value < 0) return "#8b8d91"
    if (value >= 80) return "#ff5b54"
    if (value >= 60) return "#ffbd4a"
    return "#64d98b"
  }

  Process {
    id: thermalProcess
    command: [root.thermalScript]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const data = JSON.parse(String(text || "{}"))
          root.cpuTemperature = data.cpu === null ? -1 : Number(data.cpu)
          root.gpuTemperature = data.gpu === null ? -1 : Number(data.gpu)
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: root.refresh()

  Timer {
    interval: 2000
    repeat: true
    running: true
    onTriggered: root.refresh()
  }

  Item {
    id: wakeZone
    property alias hovered: edgeHover.hovered
    width: 18
    height: 96
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter

    HoverHandler {
      id: edgeHover
      onHoveredChanged: {
        if (hovered) {
          closeTimer.stop()
          root.expanded = true
        } else {
          closeTimer.restart()
        }
      }
    }
  }

  Rectangle {
    id: card
    width: root.expanded ? root.cardWidth : (root.hasOpenApps ? 0 : 6)
    height: root.expanded ? root.cardHeight : (root.hasOpenApps ? 0 : 68)
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    radius: root.expanded ? 23 : 3
    color: root.notchColor
    clip: true
    border.width: root.expanded ? 1 : 0
    border.color: Qt.rgba(1, 1, 1, 0.12)

    Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on radius { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    HoverHandler {
      id: cardHover
      onHoveredChanged: {
        if (hovered) {
          closeTimer.stop()
          root.expanded = true
        } else {
          closeTimer.restart()
        }
      }
    }

    Column {
      id: contents
      anchors.fill: parent
      anchors.leftMargin: 18
      anchors.rightMargin: 18
      anchors.topMargin: 12
      anchors.bottomMargin: 12
      opacity: root.expanded ? 1 : 0
      visible: opacity > 0.01
      Behavior on opacity { NumberAnimation { duration: 150 } }

      Column {
        width: parent.width
        spacing: 8

        Repeater {
          model: [
            { label: "CPU", temperature: root.cpuTemperature },
            { label: "GPU", temperature: root.gpuTemperature }
          ]

          delegate: Column {
            id: temperatureRow
            required property var modelData
            width: parent.width
            spacing: 5

            Text {
              width: parent.width
              text: temperatureRow.modelData.label
              color: root.textColor
              font.family: "Adwaita Sans, Inter, sans-serif"
              font.pixelSize: 12
              font.weight: Font.Medium
              horizontalAlignment: Text.AlignHCenter
            }

            Item {
              width: parent.width
              height: 80

              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                width: 8
                height: parent.height
                radius: 4
                color: Qt.rgba(1, 1, 1, 0.2)
                clip: true

                Rectangle {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  height: temperatureRow.modelData.temperature < 0
                    ? 0
                    : parent.height * Math.max(0, Math.min(1, temperatureRow.modelData.temperature / 100))
                  radius: parent.radius
                  color: root.heatColor(temperatureRow.modelData.temperature)
                  Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                  Behavior on color { ColorAnimation { duration: 180 } }
                }
              }
            }

            Text {
              width: parent.width
              text: temperatureRow.modelData.temperature < 0 ? "--°C" : temperatureRow.modelData.temperature + "°C"
              color: root.textColor
              font.family: "Adwaita Sans, Inter, sans-serif"
              font.pixelSize: 12
              font.weight: Font.DemiBold
              horizontalAlignment: Text.AlignHCenter
            }
          }
        }
      }
    }
  }

  Timer {
    id: closeTimer
    interval: 180
    repeat: false
    onTriggered: {
      if (!cardHover.hovered && !wakeZone.hovered) root.expanded = false
    }
  }
}
