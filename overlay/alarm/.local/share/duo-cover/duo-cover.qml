import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Duo minimal startup cover: the Plymouth splash look (same logo
// asset and background) without the Commons stack. The stock
// startup-cover.qml took ~19-36 s to load on this SD card; this
// loads in a few seconds. Contract matches the stock cover +
// hold-lock patch: hold until the session is locked (two polls),
// then fade out and quit. 180 s unconditional fallback.
ShellRoot {
  id: root

  property bool duoLocked: false
  property int duoLockedPolls: 0
  property real duoElapsed: 0
  property real coverOpacity: 1

  Component.onCompleted: console.log("[duo-cover] loaded " + Date.now())

  readonly property real startProgress: 0.5
  readonly property real progress: {
    const t = duoElapsed / 10;
    return startProgress + (0.95 - startProgress) * (1 - (1 + t) * Math.exp(-t));
  }

  Process {
    id: duoLockPoll
    command: ["bash", "-c", "export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}; omarchy-shell lock status"]
    stdout: StdioCollector {
      onStreamFinished: {
        if (text.includes('"locked":true')) {
          root.duoLocked = true;
          root.duoLockedPolls++;
          console.log("[duo-cover] locked poll " + root.duoLockedPolls + " " + Date.now());
          if (root.duoLockedPolls >= 2) reveal.start();
        }
      }
    }
  }

  Timer {
    running: true
    repeat: true
    interval: 2000
    triggeredOnStart: true
    onTriggered: duoLockPoll.running = true
  }

  Timer {
    running: true
    repeat: true
    interval: 100
    onTriggered: root.duoElapsed += 0.1
  }

  Timer {
    running: true
    interval: 180000
    onTriggered: reveal.start()
  }

  SequentialAnimation {
    id: reveal

    NumberAnimation {
      target: root
      property: "coverOpacity"
      to: 0
      duration: 420
      easing.type: Easing.OutCubic
    }

    ScriptAction {
      script: Qt.quit()
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: cover

      required property var modelData

      screen: modelData
      visible: modelData.name === "DSI-1"
      color: "transparent"
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "omarchy-background"

      Rectangle {
        anchors.fill: parent
        color: "#1a1b26"
        opacity: root.coverOpacity

        Image {
          anchors.centerIn: parent
          width: Math.min(parent.width * 0.62, 810)
          height: width * 19 / 81
          source: "file:///usr/share/plymouth/themes/omarchy-duo/logo.png"
          fillMode: Image.PreserveAspectFit
          smooth: true
          opacity: root.coverOpacity
        }

        Rectangle {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: 90
          width: 300
          height: 6
          color: "#33354a"
          opacity: root.coverOpacity

          Rectangle {
            width: parent.width * root.progress
            height: parent.height
            color: "#7fdcff"
          }
        }
      }
    }
  }
}
