pragma Singleton
import QtQuick
import Quickshell

QtObject {
  function execDetached(cmd) {
    Quickshell.execDetached(cmd)
  }
}
