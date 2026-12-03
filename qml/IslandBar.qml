import Quickshell
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons as Commons

Item {
  id: root

  // Properties injected by Omarchy Shell host
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})

  // Central frame, border curvature, and geometry configuration
  FrameConfig {
    id: frameConfig
  }
  readonly property var config: frameConfig
  readonly property real maxBottomRadius: Math.max(frameConfig.bottomLeftRadius, frameConfig.bottomRightRadius)

  // Sub-millisecond Native Rust Wallpaper Color Engine
  WallpaperColorEngine {
    frameConfig: frameConfig
  }

  // Persistent Settings Bridge (~/.config/omarchy/lumania.json)
  SettingsBridge {
    frameConfig: frameConfig
  }

  // Keyboard backlight follows the same wallpaper tone
  KeyboardColorSync {
    frameConfig: frameConfig
  }

  // State consumed by host shell and overlays
  property bool barHidden: false

  // Fast reactive Hyprland probe tracking workspace window count and fullscreen state
  property bool fullscreenActive: false
  property bool hasOpenApps: false

  Process {
    id: workspaceStateProbe
    command: ["sh", "-c", "ws=$(hyprctl activeworkspace -j 2>/dev/null); win=$(hyprctl activewindow -j 2>/dev/null); mon=$(hyprctl monitors -j 2>/dev/null); echo \"$ws $win $mon\" | jq -r -s 'def has_special: (.[2] // []) | any(.specialWorkspace.name != null and .specialWorkspace.name != \"\" and .specialWorkspace.id != 0); def ws_windows: (.[0].windows // 0); def has_pinned: (.[1].pinned == true); def is_full: (.[0].hasfullscreen == true or (.[1].fullscreen != null and .[1].fullscreen > 0) or (.[1].fullscreenClient != null and .[1].fullscreenClient > 0)); (((ws_windows > 0 or has_special or has_pinned) | if . then \"1\" else \"0\" end) + \" \" + (is_full | if . then \"1\" else \"0\" end))' 2>/dev/null"]
    stdout: StdioCollector {
      onStreamFinished: {
        var raw = String(text || "").trim().split(/\s+/)
        if (raw.length >= 2) {
          var hasApps = (raw[0] === "1")
          var isFull = (raw[1] === "1")
          root.hasOpenApps = hasApps
          root.fullscreenActive = isFull
        }
      }
    }
    onExited: {
      if (root.workspaceSyncPending) root.syncWorkspaceState()
    }
  }

  // A request that arrives while the probe is in flight is replayed on exit, never dropped
  property bool workspaceSyncPending: false

  function syncWorkspaceState() {
    if (workspaceStateProbe.running) {
      root.workspaceSyncPending = true
      return
    }
    root.workspaceSyncPending = false
    workspaceStateProbe.running = true
  }

  // Coalesces Hyprland event bursts (title churn while streaming) into at most one probe per window
  Timer {
    id: workspaceSyncThrottle
    interval: 200
    repeat: false
    onTriggered: root.syncWorkspaceState()
  }

  function requestWorkspaceSync() {
    if (!workspaceSyncThrottle.running) workspaceSyncThrottle.start()
  }

  // Local island-native widgets (~/.config/omarchy/lumania-widgets/<id>/Widget.qml)
  property var localIslandWidgets: ({})
  readonly property string widgetCachePath: Quickshell.env("HOME") + "/.cache/lumania/available-widgets.json"

  Process {
    id: localWidgetScanProc
    command: ["sh", "-c", "dir=\"$HOME/.config/omarchy/lumania-widgets\"; [ -d \"$dir\" ] || { echo '[]'; exit 0; }; python3 -c 'import os, json, sys\nbase = sys.argv[1]\nout = []\nfor name in sorted(os.listdir(base)):\n  sub = os.path.join(base, name)\n  qml = os.path.join(sub, \"Widget.qml\")\n  if not os.path.isfile(qml): continue\n  meta = {}\n  mf = os.path.join(sub, \"manifest.json\")\n  if os.path.isfile(mf):\n    try:\n      with open(mf) as f: meta = json.load(f)\n    except Exception: pass\n  out.append({\"id\": str(meta.get(\"id\") or name), \"title\": str(meta.get(\"name\") or meta.get(\"displayName\") or name), \"description\": str(meta.get(\"description\") or \"Custom Lumania island widget\"), \"category\": str(meta.get(\"category\") or \"Island\"), \"qmlUrl\": \"file://\" + os.path.abspath(qml), \"slot\": str(meta.get(\"slot\") or \"both\")})\nprint(json.dumps(out))' \"$dir\""]
    stdout: StdioCollector {
      onStreamFinished: {
        var next = ({})
        try {
          var arr = JSON.parse(String(text || "[]"))
          if (Array.isArray(arr)) {
            for (var i = 0; i < arr.length; i++) {
              var w = arr[i]
              if (w && w.id) next[w.id] = w
            }
          }
        } catch (e) {}
        root.localIslandWidgets = next
        root.writeAvailableWidgetsCache()
      }
    }
  }

  function writeAvailableWidgetsCache() {
    var list = []
    var seen = ({})
    var reg = (root.barWidgetRegistry && root.barWidgetRegistry.widgets) ? root.barWidgetRegistry.widgets : ({})
    var ids = Object.keys(reg).sort()
    for (var i = 0; i < ids.length; i++) {
      var id = ids[i]
      var entry = reg[id]
      var meta = (entry && entry.metadata) ? entry.metadata : ({})
      seen[id] = true
      list.push({
        id: id,
        title: String(meta.displayName || meta.name || id),
        description: String(meta.description || ""),
        category: String(meta.category || "Bar Widget"),
        source: "omarchy"
      })
    }
    var localIds = Object.keys(root.localIslandWidgets).sort()
    for (var j = 0; j < localIds.length; j++) {
      var lid = localIds[j]
      if (seen[lid]) continue
      var lw = root.localIslandWidgets[lid]
      list.push({
        id: lid,
        title: String(lw.title || lid),
        description: String(lw.description || ""),
        category: String(lw.category || "Island"),
        source: "lumania-widget"
      })
    }
    var payload = JSON.stringify(list, null, 2) + "\n"
    Quickshell.execDetached(["sh", "-c", "mkdir -p \"$HOME/.cache/lumania\" && printf '%s' \"$1\" > \"$2\"", "sh", payload, root.widgetCachePath])
  }

  Connections {
    target: root.barWidgetRegistry
    function onRevisionChanged() {
      root.writeAvailableWidgetsCache()
    }
  }

  onBarWidgetRegistryChanged: root.writeAvailableWidgetsCache()

  Component.onCompleted: {
    root.syncWorkspaceState()
    localWidgetScanProc.running = true
  }

  // Slow safety-net poll; Hyprland events drive the fast path.
  Timer {
    interval: 5000
    running: true
    repeat: true
    onTriggered: root.syncWorkspaceState()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      root.requestWorkspaceSync()
    }
    function onFocusedWorkspaceChanged() {
      root.requestWorkspaceSync()
    }
  }
  property int borderThickness: frameConfig.borderThickness
  property int barSize: borderThickness
  property int islandTopMargin: 8
  property string fontFamily: "Adwaita Sans, Inter, -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif"
  property string position: "top"

  // Unified theme tone driven by FrameConfig (dynamic wallpaper or manual)
  property color islandColor: frameConfig.activeBorderColor
  property color islandTextColor: frameConfig.activeTextColor
  property color islandMutedColor: frameConfig.mutedColor

  Behavior on islandColor { ColorAnimation { duration: 500 } }
  Behavior on islandTextColor { ColorAnimation { duration: 500 } }
  Behavior on islandMutedColor { ColorAnimation { duration: 500 } }

  // Standard bar theme colors
  property color themeForeground: islandTextColor
  property color foreground: islandTextColor
  property color barForeground: islandTextColor
  property color background: islandColor
  property color urgent: Commons.Color ? Commons.Color.urgent : "#ff5555"

  // Shell protocol stubs
  function summonBarWidget(id) { return false }
  function hideBarWidget(id) { return false }
  function isBarWidgetOpen(id) { return false }
  function toggleTransparency() {}
  function debugBarGeometry() { return [] }
  function panelWidgetIdAt(section, index) { return null }

  // Forward search convenience methods
  property alias searchOpen: searchWindow.searchOpen
  function toggleSearch() { searchWindow.toggleSearch() }
  function openSearch() { searchWindow.openSearch() }
  function closeSearch() { searchWindow.closeSearch() }

  // Dedicated Native Notification Manager for Dynamic Island
  NotificationManager {
    id: notificationManager
  }

  // Live Timer Activity Engine for Dynamic Island
  TimerManager {
    id: timerManager
    notificationManager: notificationManager
  }

  IpcHandler {
    target: "lumania.island"

    function timer(duration: string, label: string): void {
      timerManager.startTimer(duration, label || "")
    }

    function setTimer(duration: string): void {
      timerManager.startTimer(duration, "")
    }

    function timerPause(): void {
      timerManager.togglePause()
    }

    function timerCancel(): void {
      timerManager.cancel()
    }

    function timerAddMinute(): void {
      timerManager.addSeconds(60)
    }
  }

  // 1. Top Bar Window (Top border line, corners, Dynamic Island notch & subpanel)
  TopBarWindow {
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    islandColor: root.islandColor
    islandTextColor: root.islandTextColor
    islandMutedColor: root.islandMutedColor
    fontFamily: root.fontFamily
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
    notificationManager: notificationManager
    timerManager: timerManager
    shell: root.shell
    barWidgetRegistry: root.barWidgetRegistry
    pluginRegistry: root.pluginRegistry
    barConfig: root.barConfig
    localIslandWidgets: root.localIslandWidgets
  }

  // 1b. Top-Right Tray and Omarchy Plugin Notch Window (Twin Dynamic Island)
  TopRightWindow {
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    textColor: root.islandTextColor
    mutedColor: root.islandMutedColor
    fontFamily: root.fontFamily
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
    shell: root.shell
    barWidgetRegistry: root.barWidgetRegistry
    pluginRegistry: root.pluginRegistry
    barConfig: root.barConfig
    localIslandWidgets: root.localIslandWidgets
  }

  // 1c. Top-Left Power & Session Notch Window (Twin Dynamic Island on the left)
  TopLeftWindow {
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    textColor: root.islandTextColor
    mutedColor: root.islandMutedColor
    fontFamily: root.fontFamily
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
  }

  // 2. Screen Frame Borders (Bottom, Left, Right bezel windows and dock margins)
  ScreenFrame {
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    islandColor: root.islandColor
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
  }

  // 3. Bottom-Right Control Center (corner gusset blooming into Wi-Fi/Bluetooth,
  //    brightness/volume and power profiles — replaces the old right notch)
  ControlCenterWindow {
    id: controlCenterWindow
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
    notificationManager: notificationManager
  }

  // Forward control menu convenience methods
  property alias controlOpen: controlCenterWindow.controlOpen
  function toggleControl() { controlCenterWindow.toggleControl() }
  function openControl() { controlCenterWindow.openControl() }
  function closeControl() { controlCenterWindow.closeControl() }

  // 4. Bottom Search Window (Search notch, command runner, and IPC handler)
  BottomSearchWindow {
    id: searchWindow
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    fontFamily: root.fontFamily
    shell: root.shell
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
  }

  // 5. Left Workspace Window (Top-left workspace notch showing active workspace with iOS fluid animations)
  WorkspaceWindow {
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    textColor: root.islandTextColor
    mutedColor: root.islandMutedColor
    fontFamily: root.fontFamily
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
  }

  // 6. Bottom Center Wallpaper Window (filmstrip notch for switching wallpapers)
  WallpaperWindow {
    id: wallpaperWindow
    frameConfig: frameConfig
    borderThickness: root.borderThickness
    notchColor: root.islandColor
    textColor: root.islandTextColor
    mutedColor: root.islandMutedColor
    fontFamily: root.fontFamily
    barHidden: root.barHidden
    fullscreen: root.fullscreenActive
    hasOpenApps: root.hasOpenApps
  }

  // Forward wallpaper convenience methods
  property alias wallpaperOpen: wallpaperWindow.wallpaperOpen
  function toggleWallpapers() { wallpaperWindow.toggleWallpapers() }
  function openWallpapers() { wallpaperWindow.openWallpapers() }
  function closeWallpapers() { wallpaperWindow.closeWallpapers() }
}
