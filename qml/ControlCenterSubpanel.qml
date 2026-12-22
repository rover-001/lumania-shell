import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Shapes
import Quickshell
import Quickshell.Io

// ===========================================================================
// Control Center Status Subpanel (Wi-Fi / Bluetooth)
// ---------------------------------------------------------------------------
// Blooms LEFTWARDS out of the open bottom-right control card, exactly like the
// top island's status subpanel drops downwards out of the Dynamic Island.
//  • Right edge is flush with the control card's left edge (unibody).
//  • Concave G1 flares melt the attachment into the card edge.
//  • Hover a status button in the card -> its panel opens here.
//  • Click a status button -> pins this subpanel until click-away.
// Data is owned by the control center (single source of truth); every action
// is requested upwards through signals.
// ===========================================================================
Item {
  id: root

  required property var frameConfig

  property int borderThickness: frameConfig.borderThickness
  property color notchColor: frameConfig.activeBorderColor
  property color activeTextColor: "#ffffff"
  property string fontFamily: "Adwaita Sans, Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
  readonly property string iconFont: "JetBrainsMono Nerd Font, Font Awesome 7 Free, sans-serif"

  // Active Panel: "wifi" or "bluetooth"
  property string activeTab: "wifi"

  // Visibility and Pinning State
  property bool isOpen: false
  property bool isPinned: false

  // Hover state exposed for the parent's grace-period close timer
  readonly property bool isHovered: cardHover.hovered

  // Backend state (bound from the control center)
  property var wifiData: ({
    enabled: true,
    connected: false,
    ssid: "",
    ip: "",
    signal: 0,
    networks: []
  })
  property var btData: ({
    enabled: false,
    connectedCount: 0,
    devices: []
  })
  property bool isRescanningWifi: false
  property bool isScanningBt: false
  property var dnsData: ({
    current: "",
    preset: "dhcp"
  })

  readonly property var dnsPresets: [
    { id: "cloudflare", label: "Cloudflare", desc: "1.1.1.1" },
    { id: "google", label: "Google", desc: "8.8.8.8" },
    { id: "adguard", label: "AdGuard", desc: "Ad blocking" },
    { id: "dhcp", label: "DHCP Default", desc: "Router" }
  ]

  // Reduced motion is owned by the control center (Hyprland global switch).
  property bool reduceMotion: false

  // Actions requested upwards (the control center owns the backend process)
  signal toggleWifiRequested()
  signal rescanWifiRequested()
  signal scanBluetoothRequested()
  signal connectWifiRequested(string ssid, string password)
  signal toggleBluetoothRequested()
  signal connectBluetoothRequested(string mac)
  signal disconnectBluetoothRequested(string mac)
  signal setDnsRequested(string preset)

  function openTab(tab) {
    if (root.activeTab !== tab) root.activeTab = tab
    root.isOpen = true
  }

  function close() {
    root.isPinned = false
    root.isOpen = false
    root.resetWifiPassword()
  }

  // -------------------------------------------------------------------------
  // Wi-Fi password entry
  // -------------------------------------------------------------------------
  // Secured networks without a stored profile have no key to activate with, so
  // the row opens this inline prompt instead of firing a doomed connect.
  property bool passwordPromptOpen: false
  property bool passwordBusy: false
  property string pendingSsid: ""
  property string passwordText: ""
  property string passwordError: ""

  // Read by the parent so the layer surface can take keyboard focus while the
  // field is on screen (and so hover-close holds off mid-typing).
  readonly property bool isTextInputActive: root.passwordPromptOpen
    && root.isOpen && root.activeTab === "wifi"

  function resetWifiPassword() {
    root.passwordPromptOpen = false
    root.passwordBusy = false
    root.pendingSsid = ""
    if (wifiPasswordInput) wifiPasswordInput.text = ""
    root.passwordText = ""
    root.passwordError = ""
  }

  function beginWifiConnect(net) {
    var secured = Boolean(net.security && net.security.length > 0)
    root.pendingSsid = net.ssid
    if (wifiPasswordInput) wifiPasswordInput.text = ""
    root.passwordText = ""
    root.passwordError = ""
    root.passwordBusy = false
    if (secured && !Boolean(net.saved)) {
      root.passwordPromptOpen = true
      wifiPasswordInput.forceActiveFocus()
    } else {
      root.passwordPromptOpen = false
      root.passwordBusy = true
      root.connectWifiRequested(net.ssid, "")
    }
  }

  function submitWifiPassword() {
    if (root.passwordBusy || root.passwordText.length === 0) return
    root.passwordError = ""
    root.passwordBusy = true
    root.connectWifiRequested(root.pendingSsid, root.passwordText)
  }

  // Called by the owner of the backend process once nmcli has finished.
  function wifiConnectFinished(ok, message, ssid) {
    root.passwordBusy = false
    // The panel may have been dismissed while nmcli was running; never
    // resurrect a hidden prompt (it would also steal keyboard focus).
    if (!root.isOpen || root.activeTab !== "wifi") {
      root.resetWifiPassword()
      return
    }
    if (ok) {
      root.passwordPromptOpen = false
      root.pendingSsid = ""
      if (wifiPasswordInput) wifiPasswordInput.text = ""
      root.passwordText = ""
      root.passwordError = ""
    } else {
      // A saved profile with a stale key lands here too: reopen the field so
      // the user can enter the new passphrase.
      if (ssid) root.pendingSsid = ssid
      root.passwordPromptOpen = true
      if (wifiPasswordInput) wifiPasswordInput.text = ""
      root.passwordText = ""
      root.passwordError = message || "Could not connect"
      wifiPasswordInput.forceActiveFocus()
    }
  }

  onActiveTabChanged: {
    if (root.activeTab !== "wifi") root.resetWifiPassword()
  }

  // Driver value for iOS Fluid Motion: 0.0 (closed) -> 1.0 (fully bloomed)
  readonly property real targetProgress: isOpen ? 1.0 : 0.0
  property real openProgress: targetProgress

  Behavior on openProgress {
    NumberAnimation {
      duration: root.reduceMotion
        ? (root.isOpen ? 180 : 140)
        : (root.isOpen ? 280 : 200)
      easing.type: (root.reduceMotion || !root.isOpen) ? Easing.OutCubic : Easing.OutBack
      easing.overshoot: (root.reduceMotion || !root.isOpen) ? 1.0 : 1.06
    }
  }

  // Mask item exposed to PanelWindow
  property alias maskItem: subpanelCard

  // Dimensions
  implicitWidth: frameConfig.controlSubpanelWidth

  property var cachedWifiNetworks: []
  property var cachedBtDevices: []

  onWifiDataChanged: {
    if (wifiData && wifiData.networks && wifiData.networks.length > 0) {
      cachedWifiNetworks = wifiData.networks
    }
  }

  onBtDataChanged: {
    if (btData && btData.devices && btData.devices.length > 0) {
      cachedBtDevices = btData.devices
    }
  }

  // Height follows the row count so the panel never carries empty space
  readonly property int rowPitch: 30
  readonly property real verticalPadding: (frameConfig.controlSubpanelFlareRadius * 2) + 16
  readonly property var wifiNetworks: {
    var nets = (root.wifiData.networks && root.wifiData.networks.length > 0)
      ? root.wifiData.networks
      : root.cachedWifiNetworks
    var filtered = []
    for (var i = 0; i < nets.length; i++) {
      var n = nets[i]
      if (n.ssid && n.ssid.length > 0 && n.ssid !== "--") filtered.push(n)
    }
    // The backend already lists the joined network first; keep it pinned there.
    filtered.sort(function (a, b) { return (b.active ? 1 : 0) - (a.active ? 1 : 0) })
    return filtered
  }
  readonly property var btDevices: {
    return (root.btData.devices && root.btData.devices.length > 0)
      ? root.btData.devices
      : root.cachedBtDevices
  }
  readonly property int activeRowCount: root.passwordPromptOpen
    ? 4
    : (root.activeTab === "wifi"
        ? root.wifiNetworks.length
        : (root.activeTab === "dns" ? root.dnsPresets.length : root.btDevices.length))

  // Height follows the row count so the panel never carries empty space.
  // Wi-Fi and Bluetooth include a compact header row with a rescan trigger.
  readonly property real tabHeaderHeight: (root.activeTab === "wifi" && !root.passwordPromptOpen) || root.activeTab === "bluetooth"
    ? 26
    : 0
  // Critically damped: the mask window must never overshoot past the bounds.
  FluidSpring {
    id: heightSpring
    target: Math.min(frameConfig.controlSubpanelHeight,
                     root.verticalPadding + root.tabHeaderHeight + (Math.max(1, root.activeRowCount) * root.rowPitch))
    response: 0.32
    dampingFraction: 1.0
    epsilon: 0.5
    reduceMotion: root.reduceMotion
  }

  implicitHeight: heightSpring.value

  // Fluid Motion Transforms (blooms out of the right attachment edge)
  opacity: Math.max(0.0, Math.min(1.0, openProgress * 1.15))
  scale: 0.94 + (0.06 * openProgress)
  transformOrigin: Item.Right
  visible: openProgress > 0.01

  // -------------------------------------------------------------------------
  // Main Container (Unibody shape, flush right edge, concave G1 flares)
  // -------------------------------------------------------------------------
  Item {
    id: subpanelCard
    anchors.fill: parent

    HoverHandler {
      id: cardHover
    }

    Shape {
      id: cardShape
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer

      readonly property real w: subpanelCard.width
      readonly property real h: subpanelCard.height

      // Radii are clamped against the live panel size so a two-row panel never
      // gets a flare/corner pair taller than itself (which would kink the path).
      readonly property real rf: Math.max(2, Math.min(root.frameConfig.controlSubpanelFlareRadius,
                                                     h * 0.30, w * 0.5))
      readonly property real rc: Math.max(2, Math.min(root.frameConfig.controlSubpanelCornerRadius,
                                                     (h - 2 * Math.min(root.frameConfig.controlSubpanelFlareRadius, h * 0.30)) / 2,
                                                     w - Math.min(root.frameConfig.controlSubpanelFlareRadius, h * 0.30)))
      readonly property real flareR: rf
      readonly property real rCorner: rc

      // Bezier tension. 0.5523 reproduces a true quarter circle; pushing it
      // higher flattens the tangent run-off for a continuous-curvature squircle.
      readonly property real tension: 0.62

      ShapePath {
        strokeWidth: 0
        strokeColor: "transparent"
        fillColor: root.notchColor
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin

        // Start at the top of the flush right edge (contact with control card)
        startX: cardShape.w
        startY: 0

        // Top-right concave flare: melts the contact edge into the top edge
        PathCubic {
          x: cardShape.w - cardShape.rf
          y: cardShape.rf
          control1X: cardShape.w
          control1Y: cardShape.rf * cardShape.tension
          control2X: cardShape.w - cardShape.rf + (cardShape.rf * cardShape.tension)
          control2Y: cardShape.rf
        }

        // Top edge running left towards the free end
        PathLine {
          x: cardShape.rc
          y: cardShape.rf
        }

        // Top-left rounded corner (free end)
        PathCubic {
          x: 0
          y: cardShape.rf + cardShape.rc
          control1X: cardShape.rc - (cardShape.rc * cardShape.tension)
          control1Y: cardShape.rf
          control2X: 0
          control2Y: cardShape.rf + (cardShape.rc * (1 - cardShape.tension))
        }

        // Left free edge
        PathLine {
          x: 0
          y: cardShape.h - cardShape.rf - cardShape.rc
        }

        // Bottom-left rounded corner (free end)
        PathCubic {
          x: cardShape.rc
          y: cardShape.h - cardShape.rf
          control1X: 0
          control1Y: cardShape.h - cardShape.rf - (cardShape.rc * (1 - cardShape.tension))
          control2X: cardShape.rc - (cardShape.rc * cardShape.tension)
          control2Y: cardShape.h - cardShape.rf
        }

        // Bottom edge running right towards the contact edge
        PathLine {
          x: cardShape.w - cardShape.rf
          y: cardShape.h - cardShape.rf
        }

        // Bottom-right concave flare back into the flush contact edge
        PathCubic {
          x: cardShape.w
          y: cardShape.h
          control1X: cardShape.w - cardShape.rf + (cardShape.rf * cardShape.tension)
          control1Y: cardShape.h - cardShape.rf
          control2X: cardShape.w
          control2Y: cardShape.h - (cardShape.rf * cardShape.tension)
        }

        // Flush right contact edge (closes the path at the start point)
        PathLine {
          x: cardShape.w
          y: 0
        }
      }
    }

    // =========================================================================
    // PANEL 1: MINIMAL WI-FI VIEW
    // =========================================================================
    ColumnLayout {
      id: wifiView
      anchors.fill: parent
      anchors.leftMargin: 12
      anchors.rightMargin: cardShape.flareR + 14
      anchors.topMargin: cardShape.flareR + 8
      anchors.bottomMargin: cardShape.flareR + 8
      spacing: 6
      visible: root.activeTab === "wifi"

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 20
        visible: !root.passwordPromptOpen
        spacing: 6

        Text {
          text: !root.wifiData.enabled
            ? "Wi-Fi"
            : (root.isRescanningWifi ? "Scanning for networks..." : "Wi-Fi")
          font.family: root.fontFamily
          font.pixelSize: 10
          font.weight: Font.DemiBold
          color: Qt.rgba(255, 255, 255, root.isRescanningWifi ? 0.90 : 0.65)
          Layout.fillWidth: true
          elide: Text.ElideRight
        }

        Rectangle {
          width: 20
          height: 20
          radius: 10
          visible: root.wifiData.enabled
          color: wifiScanHover.hovered ? Qt.rgba(255, 255, 255, 0.16) : "transparent"

          HoverHandler { id: wifiScanHover }
          TapHandler {
            enabled: !root.isRescanningWifi
            onTapped: root.rescanWifiRequested()
          }

          Text {
            anchors.centerIn: parent
            text: "󰑐"
            font.family: root.iconFont
            font.pixelSize: 12
            color: Qt.rgba(255, 255, 255, root.isRescanningWifi ? 0.40 : 0.80)
          }
        }
      }

      // Available networks — bare list, no enclosing box
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true

        ListView {
          id: wifiList
          anchors.fill: parent
          spacing: 2
          boundsBehavior: Flickable.StopAtBounds
          visible: root.wifiData.enabled && !root.passwordPromptOpen

          model: root.wifiNetworks

          delegate: Rectangle {
            id: netItem
            width: wifiList.width
            height: 28
            radius: 6

            // Press feedback lands on touch-down (not on release) — 120ms ease
            // is a passive colour change, so no spring is needed here.
            readonly property bool isPressed: netTap.pressed

            color: netItem.isPressed
              ? Qt.rgba(255, 255, 255, 0.24)
              : (netItemHover.hovered ? Qt.rgba(255, 255, 255, 0.15) : "transparent")

            // Passive colour feedback eases out; press highlight still lands
            // instantly on touch-down.
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            HoverHandler { id: netItemHover }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              spacing: 6

              Text {
                text: {
                  var sig = modelData.signal || 50
                  if (sig > 75) return "󰤨"
                  if (sig > 50) return "󰤥"
                  if (sig > 25) return "󰤢"
                  return "󰤟"
                }
                font.family: root.iconFont
                font.pixelSize: 13
                color: modelData.active ? "#ffffff" : Qt.rgba(255, 255, 255, 0.70)
              }

              Text {
                textFormat: Text.PlainText // untrusted external text: never parse as markup
                text: modelData.ssid
                font.family: root.fontFamily
                font.pixelSize: 11
                font.weight: modelData.active ? Font.DemiBold : Font.Normal
                color: "#ffffff"
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                visible: Boolean(modelData.active)
                text: "Active"
                font.family: root.fontFamily
                font.pixelSize: 9
                font.weight: Font.Bold
                color: "#ffffff"
              }

              Text {
                visible: !modelData.active && modelData.security && modelData.security.length > 0
                text: "󰌾"
                font.family: root.iconFont
                font.pixelSize: 10
                color: Qt.rgba(255, 255, 255, 0.60)
              }
            }

            TapHandler {
              id: netTap
              onTapped: {
                if (!modelData.active) {
                  root.beginWifiConnect(modelData)
                }
              }
            }
          }
        }

        // Empty / disabled state placeholder
        Text {
          anchors.centerIn: parent
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          visible: !root.passwordPromptOpen && (!root.wifiData.enabled || wifiList.count === 0)
          text: !root.wifiData.enabled
            ? "Wi-Fi off"
            : (root.isRescanningWifi ? "Scanning for networks..."
                : (root.wifiData.connected ? "No other networks" : "No networks found"))
          font.family: root.fontFamily
          font.pixelSize: 11
          color: Qt.rgba(255, 255, 255, 0.60)
        }

        // ---------------------------------------------------------------------
        // Inline password entry for secured networks with no stored profile
        // ---------------------------------------------------------------------
        ColumnLayout {
          id: wifiPasswordPrompt
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          spacing: 6
          visible: root.passwordPromptOpen

          RowLayout {
            spacing: 6

            Text {
              text: "󰌾"
              font.family: root.iconFont
              font.pixelSize: 11
              color: Qt.rgba(255, 255, 255, 0.70)
            }

            Text {
              textFormat: Text.PlainText // untrusted external text: never parse as markup
              text: root.pendingSsid
              font.family: root.fontFamily
              font.pixelSize: 11
              font.weight: Font.DemiBold
              color: "#ffffff"
              elide: Text.ElideRight
              Layout.fillWidth: true
            }
          }

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 30
            radius: 6
            color: Qt.rgba(255, 255, 255, 0.14)
            border.width: 1
            border.color: wifiPasswordInput.activeFocus
              ? Qt.rgba(255, 255, 255, 0.38)
              : Qt.rgba(255, 255, 255, 0.18)

            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            TextInput {
              id: wifiPasswordInput
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              verticalAlignment: TextInput.AlignVCenter
              echoMode: TextInput.Password
              passwordCharacter: "•"
              selectByMouse: true
              clip: true
              focus: root.passwordPromptOpen
              enabled: !root.passwordBusy
              font.family: root.fontFamily
              font.pixelSize: 11
              maximumLength: 128
              color: "#ffffff"
              selectionColor: Qt.rgba(255, 255, 255, 0.35)
              selectedTextColor: "#ffffff"

              BoundedPaste {
                id: wifiPasswordPaste
                targetInput: wifiPasswordInput
              }

              // Intercept native middle-button PRIMARY paste so it cannot bypass BoundedPaste.
              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.MiddleButton
                onPressed: function(mouse) {
                  mouse.accepted = true
                  wifiPasswordInput.forceActiveFocus()
                  wifiPasswordPaste.paste(true)
                }
              }

              Keys.onPressed: function(event) {
                var controlPaste = (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V
                var insertPaste = (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert
                if (controlPaste || insertPaste) {
                  wifiPasswordPaste.paste()
                  event.accepted = true
                }
              }

              onTextChanged: root.passwordText = text
              onAccepted: root.submitWifiPassword()

              Keys.onReturnPressed: root.submitWifiPassword()
              Keys.onEnterPressed: root.submitWifiPassword()
              Keys.onEscapePressed: root.resetWifiPassword()

              Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                text: root.passwordBusy ? "Connecting…" : "Password"
                font.family: root.fontFamily
                font.pixelSize: 11
                color: Qt.rgba(255, 255, 255, 0.55)
                visible: !wifiPasswordInput.text
              }
            }
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            visible: root.passwordError.length > 0
            text: root.passwordError
            font.family: root.fontFamily
            font.pixelSize: 10
            color: Qt.rgba(255, 255, 255, 0.90)
            elide: Text.ElideRight
          }

          RowLayout {
            spacing: 6

            Item { Layout.fillWidth: true }

            Rectangle {
              Layout.preferredHeight: 24
              Layout.preferredWidth: 56
              radius: 12
              color: cancelPasswordHover.hovered
                ? Qt.rgba(255, 255, 255, 0.16)
                : "transparent"

              HoverHandler { id: cancelPasswordHover }

              Text {
                anchors.centerIn: parent
                text: "Cancel"
                font.family: root.fontFamily
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: Qt.rgba(255, 255, 255, 0.75)
              }

              TapHandler {
                onTapped: root.resetWifiPassword()
              }
            }

            Rectangle {
              id: joinWifiButton
              Layout.preferredHeight: 24
              Layout.preferredWidth: 56
              radius: 12
              readonly property bool canJoin: root.passwordText.length > 0 && !root.passwordBusy
              color: joinWifiButton.canJoin
                ? (joinPasswordHover.hovered ? Qt.rgba(255, 255, 255, 0.88) : "#ffffff")
                : Qt.rgba(255, 255, 255, 0.16)

              HoverHandler { id: joinPasswordHover }

              Text {
                anchors.centerIn: parent
                text: "Join"
                font.family: root.fontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                color: joinWifiButton.canJoin
                  ? root.notchColor
                  : Qt.rgba(255, 255, 255, 0.60)
              }

              TapHandler {
                onTapped: root.submitWifiPassword()
              }
            }
          }
        }
      }
    }

    // =========================================================================
    // PANEL 2: MINIMAL BLUETOOTH VIEW
    // =========================================================================
    ColumnLayout {
      id: btView
      anchors.fill: parent
      anchors.leftMargin: 12
      anchors.rightMargin: cardShape.flareR + 14
      anchors.topMargin: cardShape.flareR + 8
      anchors.bottomMargin: cardShape.flareR + 8
      spacing: 6
      visible: root.activeTab === "bluetooth"

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 20
        spacing: 6

        Text {
          text: !root.btData.enabled
            ? "Bluetooth"
            : (root.isScanningBt ? "Scanning for devices..." : "Bluetooth")
          font.family: root.fontFamily
          font.pixelSize: 10
          font.weight: Font.DemiBold
          color: Qt.rgba(255, 255, 255, root.isScanningBt ? 0.90 : 0.65)
          Layout.fillWidth: true
          elide: Text.ElideRight
        }

        Rectangle {
          width: 20
          height: 20
          radius: 10
          visible: root.btData.enabled
          color: btScanHover.hovered ? Qt.rgba(255, 255, 255, 0.16) : "transparent"

          HoverHandler { id: btScanHover }
          TapHandler {
            enabled: !root.isScanningBt
            onTapped: root.scanBluetoothRequested()
          }

          Text {
            anchors.centerIn: parent
            text: "󰑐"
            font.family: root.iconFont
            font.pixelSize: 12
            color: Qt.rgba(255, 255, 255, root.isScanningBt ? 0.40 : 0.80)
          }
        }
      }

      // Paired & known devices — bare list, no enclosing box
      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true

        ListView {
          id: btList
          anchors.fill: parent
          spacing: 2
          boundsBehavior: Flickable.StopAtBounds
          visible: root.btData.enabled
          model: root.btDevices

          delegate: Rectangle {
            id: btItem
            width: btList.width
            height: 28
            radius: 6

            readonly property bool isPressed: btTap.pressed

            color: btItem.isPressed
              ? Qt.rgba(255, 255, 255, 0.24)
              : (btItemHover.hovered ? Qt.rgba(255, 255, 255, 0.15) : "transparent")

            // Passive colour feedback eases out; press highlight still lands
            // instantly on touch-down.
            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            HoverHandler { id: btItemHover }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              spacing: 6

              Text {
                text: {
                  if (modelData.icon === "gamepad") return "󰊴"
                  if (modelData.icon === "audio-card" || modelData.icon === "headset") return "󰋋"
                  return "󰂯"
                }
                font.family: root.iconFont
                font.pixelSize: 13
                color: modelData.connected ? "#ffffff" : Qt.rgba(255, 255, 255, 0.70)
              }

              Text {
                textFormat: Text.PlainText // untrusted external text: never parse as markup
                text: modelData.name
                font.family: root.fontFamily
                font.pixelSize: 11
                font.weight: modelData.connected ? Font.DemiBold : Font.Normal
                color: "#ffffff"
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                text: modelData.connected ? "Disconnect" : "Connect"
                font.family: root.fontFamily
                font.pixelSize: 10
                font.weight: Font.DemiBold
                color: modelData.connected ? "#ffffff" : Qt.rgba(255, 255, 255, 0.80)
              }
            }

            TapHandler {
              id: btTap
              onTapped: {
                if (modelData.connected) root.disconnectBluetoothRequested(modelData.mac)
                else root.connectBluetoothRequested(modelData.mac)
              }
            }
          }

        }

        // Empty / disabled state placeholder
        Text {
          anchors.centerIn: parent
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          visible: !root.btData.enabled || btList.count === 0
          text: !root.btData.enabled
            ? "Bluetooth off"
            : (root.isScanningBt ? "Scanning for devices..." : "No devices found")
          font.family: root.fontFamily
          font.pixelSize: 11
          color: Qt.rgba(255, 255, 255, 0.60)
        }
      }
    }

    // -----------------------------------------------------------------------
    // DNS resolver presets (same presets as the top island DNS menu)
    // -----------------------------------------------------------------------
    ColumnLayout {
      id: dnsView
      anchors.fill: parent
      anchors.leftMargin: 12
      anchors.rightMargin: cardShape.flareR + 14
      anchors.topMargin: cardShape.flareR + 8
      anchors.bottomMargin: cardShape.flareR + 8
      spacing: 8
      visible: root.activeTab === "dns"

      Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true

        ListView {
          id: dnsList
          anchors.fill: parent
          spacing: 2
          boundsBehavior: Flickable.StopAtBounds
          model: root.dnsPresets

          delegate: Rectangle {
            id: dnsItem
            width: dnsList.width
            height: 28
            radius: 6

            readonly property bool isSelected: root.dnsData.preset === modelData.id

            color: dnsItem.isSelected
              ? Qt.rgba(255, 255, 255, 0.24)
              : (dnsItemHover.hovered ? Qt.rgba(255, 255, 255, 0.15) : "transparent")

            Behavior on color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            HoverHandler { id: dnsItemHover }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              spacing: 6

              Rectangle {
                width: 8
                height: 8
                radius: 4
                color: dnsItem.isSelected ? "#ffffff" : Qt.rgba(255, 255, 255, 0.30)
              }

              Text {
                text: modelData.label
                font.family: root.fontFamily
                font.pixelSize: 11
                font.weight: dnsItem.isSelected ? Font.DemiBold : Font.Normal
                color: "#ffffff"
                elide: Text.ElideRight
                Layout.fillWidth: true
              }

              Text {
                text: modelData.desc
                font.family: root.fontFamily
                font.pixelSize: 9
                color: Qt.rgba(255, 255, 255, 0.65)
              }
            }

            TapHandler {
              id: dnsTap
              onTapped: root.setDnsRequested(modelData.id)
            }
          }
        }
      }
    }
  }
}
