import QtQuick
import Quickshell.Io

// Read clipboard text outside Qt's synchronous Wayland clipboard path and cap
// both the byte count and total read duration delivered to a TextInput.
Item {
  id: root

  property var targetInput
  property bool pendingPrimary: false

  function paste(usePrimary) {
    if (!targetInput || clipboardReader.running) return
    pendingPrimary = Boolean(usePrimary)
    clipboardReader.command = pendingPrimary
      ? ["sh", "-c", "timeout 1 wl-paste --primary --no-newline --type text/plain 2>/dev/null | head -c 4097"]
      : ["sh", "-c", "timeout 1 wl-paste --no-newline --type text/plain 2>/dev/null | head -c 4097"]
    readTimeoutTimer.restart()
    clipboardReader.running = true
  }

  Component.onDestruction: {
    readTimeoutTimer.stop()
    if (clipboardReader.running) {
      clipboardReader.running = false
    }
  }

  Timer {
    id: readTimeoutTimer
    interval: 1500
    repeat: false
    onTriggered: {
      if (clipboardReader.running) {
        clipboardReader.running = false
      }
    }
  }

  Process {
    id: clipboardReader

    onRunningChanged: {
      if (!running) {
        readTimeoutTimer.stop()
      }
    }

    stdout: StdioCollector {
      onStreamFinished: {
        readTimeoutTimer.stop()
        if (!root.targetInput || !root.targetInput.activeFocus || text.length === 0 || text.length > 4096) return

        var start = root.targetInput.selectionStart
        var end = root.targetInput.selectionEnd
        var insertion = text.replace(/[\r\n\0]/g, "")
        var available = root.targetInput.maximumLength - (root.targetInput.text.length - (end - start))
        insertion = insertion.slice(0, Math.max(0, available))
        if (insertion.length === 0) return
        root.targetInput.remove(start, end)
        root.targetInput.insert(start, insertion)
        root.targetInput.cursorPosition = start + insertion.length
      }
    }
  }
}
