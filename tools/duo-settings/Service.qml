import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property bool panelVisible: false

  readonly property var targetScreen: {
    var found = null
    for (var i = 0; i < Quickshell.screens.length; i++) {
      if (Quickshell.screens[i].name === "DP-1") { found = Quickshell.screens[i]; break }
    }
    if (!found && Quickshell.screens.length > 0) found = Quickshell.screens[0]
    found
  }

  PanelWindow {
    id: panelWindow
    visible: root.panelVisible
    anchors { top: true; bottom: true; left: true; right: true }
    screen: root.targetScreen
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "duo-settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    color: Commons.Color.background

    SettingsView {
      anchors.fill: parent
      onCloseRequested: root.panelVisible = false
    }
  }

  ShellIpc {
    target: "duo-settings"

    function toggle(): string {
      root.panelVisible = !root.panelVisible
      return root.panelVisible ? "shown" : "hidden"
    }

    function show(): string {
      root.panelVisible = true
      return "shown"
    }

    function hide(): string {
      root.panelVisible = false
      return "hidden"
    }
  }
}
