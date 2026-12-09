import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  signal closeRequested()

  property int suspendAfter: 300
  property bool patternInvisible: false
  property int idleLock: 300
  property int idleScreensaver: 150
  property int changeStep: 1
  property bool resetArmed: false
  property string actionText: ""

  function applyConfig(cfg) {
    if (cfg.suspend_after !== undefined) suspendAfter = cfg.suspend_after
    if (cfg.pattern_invisible !== undefined) patternInvisible = cfg.pattern_invisible === 1
    if (cfg.idle_lock !== undefined) idleLock = cfg.idle_lock
    if (cfg.idle_screensaver !== undefined) idleScreensaver = cfg.idle_screensaver
  }

  function runCfg(args) {
    if (cfgProc.running) cfgProc.running = false
    cfgProc.command = ["/usr/local/bin/duo-lock-config"].concat(args)
    cfgProc.running = true
  }

  function setKey(key, value) { runCfg(["set", key, String(value)]) }
  function reloadCfg() { runCfg(["get"]) }

  onVisibleChanged: if (visible) reloadCfg()
  Component.onCompleted: reloadCfg()

  Process {
    id: cfgProc
    stdinEnabled: false
    stdout: SplitParser {
      onRead: function (line) {
        try { root.applyConfig(JSON.parse(line)) } catch (e) {}
      }
    }
    onExited: function (exitCode) {
      if (exitCode !== 0) root.actionText = "duo-lock-config failed (" + exitCode + ")"
    }
  }

  Process {
    id: resetProc
    command: [Quickshell.env("HOME") + "/.local/bin/duo-factory-reset", "--settings", "--yes"]
    stdout: SplitParser {
      onRead: function (line) { root.actionText = line }
    }
    onExited: function (exitCode) {
      root.resetArmed = false
      if (exitCode === 0) {
        root.actionText = "Settings reset. Next lock asks for a new pattern."
        root.reloadCfg()
      } else {
        root.actionText = "Factory reset failed (" + exitCode + ")"
      }
    }
  }

  Timer {
    id: armTimer
    interval: 5000
    onTriggered: root.resetArmed = false
  }

  MouseArea {
    anchors.fill: parent
    onClicked: root.closeRequested()
  }

  component StepperRow: Row {
    property string label: ""
    property int value: 0
    property int step: 60
    property int minValue: 0
    property int maxValue: 3600
    signal changed(int newValue)
    spacing: 12

    Text {
      width: 290
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: parent.label
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Rectangle {
      width: 48
      height: 40
      radius: 10
      color: Commons.Color.lock.background
      border.width: 1
      border.color: "#45475a"
      Text {
        anchors.centerIn: parent
        text: "−"
        color: Commons.Color.lock.text
        font.pixelSize: Style.font.heading
      }
      MouseArea {
        anchors.fill: parent
        onClicked: {
          var v = Math.max(parent.parent.minValue, parent.parent.value - parent.parent.step)
          if (v !== parent.parent.value) parent.parent.changed(v)
        }
      }
    }

    Text {
      width: 86
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: parent.value + "s"
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Rectangle {
      width: 48
      height: 40
      radius: 10
      color: Commons.Color.lock.background
      border.width: 1
      border.color: "#45475a"
      Text {
        anchors.centerIn: parent
        text: "+"
        color: Commons.Color.lock.text
        font.pixelSize: Style.font.heading
      }
      MouseArea {
        anchors.fill: parent
        onClicked: {
          var v = Math.min(parent.parent.maxValue, parent.parent.value + parent.parent.step)
          if (v !== parent.parent.value) parent.parent.changed(v)
        }
      }
    }
  }

  component ToggleRow: Row {
    property string label: ""
    property bool checked: false
    signal toggledByUser(bool nowChecked)
    spacing: 12

    Text {
      width: 290
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: parent.label
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Rectangle {
      width: 60
      height: 34
      radius: 17
      color: parent.checked ? "#cba6f7" : Commons.Color.lock.background
      border.width: 1
      border.color: "#45475a"

      Rectangle {
        width: 26
        height: 26
        radius: 13
        y: 4
        x: parent.parent.checked ? 30 : 4
        color: Commons.Color.lock.text
      }

      MouseArea {
        anchors.fill: parent
        onClicked: parent.parent.toggledByUser(!parent.parent.checked)
      }
    }
  }

  Flickable {
    anchors.fill: parent
    anchors.margins: 16
    contentWidth: width
    contentHeight: col.implicitHeight + 32
    clip: true

  Column {
    id: col
    anchors.horizontalCenter: parent.horizontalCenter
    y: 16
    width: 620
    spacing: 18

    Row {
      width: parent.width
      Text {
        id: duoTitle
        textFormat: Text.PlainText
        text: "Duo Settings"
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Math.round(Style.font.heading * 1.7)
        font.bold: true
      }
      Item { width: Math.max(0, parent.width - duoTitle.implicitWidth - 96 - 12); height: 1 }
      Rectangle {
        width: 96
        height: 44
        radius: 10
        color: Commons.Color.lock.background
        border.width: 1
        border.color: "#45475a"
        Text {
          anchors.centerIn: parent
          text: "Close"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
        }
        MouseArea {
          anchors.fill: parent
          onClicked: root.closeRequested()
        }
      }
    }

    Text {
      textFormat: Text.PlainText
      text: "Lock"
      color: Commons.Color.lock.placeholder
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.bold: true
    }

    ToggleRow {
      label: "Hide pattern lines"
      checked: root.patternInvisible
      onToggledByUser: function (nowChecked) {
        root.patternInvisible = nowChecked
        root.setKey("pattern_invisible", nowChecked ? 1 : 0)
      }
    }

    StepperRow {
      label: "Suspend after blank"
      value: root.suspendAfter
      step: 60
      onChanged: function (v) { root.suspendAfter = v; root.setKey("suspend_after", v) }
    }

    StepperRow {
      label: "Idle lock delay"
      value: root.idleLock
      step: 60
      onChanged: function (v) { root.idleLock = v; root.setKey("idle_lock", v) }
    }

    StepperRow {
      label: "Idle screensaver delay"
      value: root.idleScreensaver
      step: 30
      onChanged: function (v) { root.idleScreensaver = v; root.setKey("idle_screensaver", v) }
    }

    Text {
      textFormat: Text.PlainText
      text: "Unlock pattern"
      color: Commons.Color.lock.placeholder
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      text: root.changeStep === 1 ? "1) Draw the current pattern"
        : (root.changeStep === 2 ? "2) Draw the new pattern (twice)" : "Pattern changed")
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Item {
      width: 400
      height: 400
      anchors.horizontalCenter: parent.horizontalCenter

      PatternView {
        id: pad
        anchors.fill: parent
        inputEnabled: true

        onVerified: function (ok) {
          if (!ok) return
          if (root.changeStep === 1) {
            pad.changeCurrent = pad.lastSubmitted
            pad.changeMode = true
            pad.firstPattern = ""
            pad.statusText = "Draw the new pattern"
            root.changeStep = 2
          } else if (root.changeStep === 2) {
            root.changeStep = 3
          }
        }
      }
    }

    Row {
      visible: root.changeStep === 3
      spacing: 12
      Rectangle {
        width: 220
        height: 44
        radius: 10
        color: Commons.Color.lock.background
        border.width: 1
        border.color: "#45475a"
        Text {
          anchors.centerIn: parent
          text: "Change again"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
        }
        MouseArea {
          anchors.fill: parent
          onClicked: {
            pad.changeMode = false
            pad.resetInput()
            pad.statusText = "Draw current pattern"
            root.changeStep = 1
          }
        }
      }
    }

    Text {
      textFormat: Text.PlainText
      text: "Factory reset"
      color: Commons.Color.lock.placeholder
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.bold: true
    }

    Text {
      width: parent.width
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: "Deletes the unlock pattern and restores lock defaults. Your files are kept. The next lock asks for a new pattern."
      color: Commons.Color.lock.text
      opacity: 0.85
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Rectangle {
      width: 340
      height: 48
      radius: 10
      color: root.resetArmed ? Commons.Color.lock.textError : Commons.Color.lock.background
      Text {
        anchors.centerIn: parent
        text: root.resetArmed ? "Tap again to confirm reset" : "Reset lock settings & pattern…"
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.bold: true
      }
      MouseArea {
        anchors.fill: parent
        onClicked: {
          if (!root.resetArmed) {
            root.resetArmed = true
            armTimer.restart()
          } else {
            resetProc.running = true
          }
        }
      }
    }

    Text {
      width: parent.width
      wrapMode: Text.Wrap
      visible: text.length > 0
      textFormat: Text.PlainText
      text: root.actionText
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }
  }
  }
}
