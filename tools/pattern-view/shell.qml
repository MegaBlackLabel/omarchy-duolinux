import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
  Variants {
    model: Quickshell.screens
    delegate: PanelWindow {
      required property var modelData
      screen: modelData
      visible: modelData.name === "DP-1"
      anchors { top: true; bottom: true; left: true; right: true }
      color: "#101014"
      WlrLayershell.namespace: "duo-pattern-preview"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      PatternView {
        anchors.fill: parent
        onVerified: function(ok) { console.log("DUO-PATTERN preview verified:", ok) }
      }
    }
  }
}
