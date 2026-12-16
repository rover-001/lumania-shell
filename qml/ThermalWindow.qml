pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Ui

Item {
  id: root

  required property var frameConfig
  property int borderThickness: frameConfig.borderThickness
  property color notchColor: frameConfig.activeBorderColor
  property color textColor: frameConfig.activeTextColor
  property color mutedColor: frameConfig.mutedColor
  property bool fullscreen: false
  property bool barHidden: false
  property bool hasOpenApps: false

  Variants {
    model: Quickshell.screens

    delegate: Component {
      PanelWindow {
        id: thermalWindow
        required property var modelData
        screen: modelData

        visible: !root.barHidden && !root.fullscreen && !remapGuardThermal.remapping

        ScreenMoveRemap {
          id: remapGuardThermal
          window: thermalWindow
        }

        anchors { right: true; top: true; bottom: true }
        implicitWidth: 278
        color: "transparent"
        surfaceFormat.opaque: false
        WlrLayershell.namespace: "lumania-thermal-notch"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore

        mask: Region {
          Region { item: thermalNotch.card }
          Region { item: thermalNotch.wakeZone }
        }

        ThermalNotch {
          id: thermalNotch
          anchors.fill: parent
          frameConfig: root.frameConfig
          borderThickness: root.borderThickness
          notchColor: root.notchColor
          textColor: root.textColor
          mutedColor: root.mutedColor
          hasOpenApps: root.hasOpenApps
        }

      }
    }
  }
}
