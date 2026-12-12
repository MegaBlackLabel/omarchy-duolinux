import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  signal closeRequested()

  property string view: "main"
  property int suspendAfter: 300
  property bool patternInvisible: false
  property int idleLock: 300
  property int idleScreensaver: 150
  property string govMode: "performance"
  property bool govStopSilent: false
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
  function reloadGov() {
    if (govProc.running) { root.govStopSilent = true; govProc.running = false }
    govProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-governor-config", "get"]
    govProc.running = true
  }
  function setGov(mode) {
    if (govProc.running) { root.govStopSilent = true; govProc.running = false }
    govProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-governor-config", "set", mode]
    govProc.running = true
  }

  onVisibleChanged: if (visible) { reloadCfg(); reloadGov() }
  Component.onCompleted: { reloadCfg(); reloadGov() }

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
    id: govProc
    stdinEnabled: false
    stdout: SplitParser {
      onRead: function (line) {
        var m = line.trim()
        if (m === "performance" || m === "balanced" || m === "powersave") root.govMode = m
      }
    }
    onExited: function (exitCode) {
      if (root.govStopSilent) root.govStopSilent = false
      else if (exitCode !== 0) root.actionText = "duo-governor-config failed (" + exitCode + ")"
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
        root.actionText = "Done. Next lock asks for a new pattern."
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

  component StepperRow: Column {
    id: stepperRoot
    property string label: ""
    property int value: 0
    property int step: 60
    property int minValue: 0
    property int maxValue: 3600
    signal changed(int newValue)
    spacing: 4

    Text {
      width: 340
      textFormat: Text.PlainText
      text: stepperRoot.label
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Row {
      spacing: 10

      Rectangle {
        width: 48
        height: 38
        radius: 10
        color: Commons.Color.lock.background
        border.width: 1
        border.color: Commons.Color.muted
        Text {
          anchors.centerIn: parent
          text: "−"
          color: Commons.Color.lock.text
          font.pixelSize: Style.font.heading
        }
        MouseArea {
          anchors.fill: parent
          onClicked: {
            var v = Math.max(stepperRoot.minValue, stepperRoot.value - stepperRoot.step)
            if (v !== stepperRoot.value) stepperRoot.changed(v)
          }
        }
      }

      Text {
        width: 80
        height: 38
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: stepperRoot.value + "s"
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }

      Rectangle {
        width: 48
        height: 38
        radius: 10
        color: Commons.Color.lock.background
        border.width: 1
        border.color: Commons.Color.muted
        Text {
          anchors.centerIn: parent
          text: "+"
          color: Commons.Color.lock.text
          font.pixelSize: Style.font.heading
        }
        MouseArea {
          anchors.fill: parent
          onClicked: {
            var v = Math.min(stepperRoot.maxValue, stepperRoot.value + stepperRoot.step)
            if (v !== stepperRoot.value) stepperRoot.changed(v)
          }
        }
      }
    }
  }

  component ToggleRow: Row {
    id: toggleRoot
    property string label: ""
    property bool checked: false
    signal toggledByUser(bool nowChecked)
    spacing: 12

    Text {
      width: 260
      height: 34
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: toggleRoot.label
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Rectangle {
      width: 60
      height: 34
      radius: 17
      color: toggleRoot.checked ? Commons.Color.accent : Commons.Color.lock.background
      border.width: 1
      border.color: Commons.Color.muted

      Rectangle {
        width: 26
        height: 26
        radius: 13
        y: 4
        x: toggleRoot.checked ? 30 : 4
        color: Commons.Color.lock.text
      }

      MouseArea {
        anchors.fill: parent
        onClicked: toggleRoot.toggledByUser(!toggleRoot.checked)
      }
    }
  }

  component SummaryRow: Row {
    id: summaryRoot
    property string label: ""
    property string value: ""
    spacing: 10

    Text {
      width: 170
      textFormat: Text.PlainText
      text: summaryRoot.label
      color: Commons.Color.lock.text
      opacity: 0.8
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }

    Text {
      textFormat: Text.PlainText
      text: summaryRoot.value
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.bold: true
    }
  }

  Rectangle {
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.topMargin: 16
    anchors.leftMargin: 16
    width: 96
    height: 44
    radius: 10
    visible: root.view !== "main"
    color: Commons.Color.lock.background
    border.width: 1
    border.color: Commons.Color.muted
    Text {
      anchors.centerIn: parent
      text: "‹ Back"
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
    }
    MouseArea {
      anchors.fill: parent
      onClicked: root.view = "main"
    }
  }

  Text {
    id: duoTitle
    anchors.top: parent.top
    anchors.topMargin: 20
    anchors.horizontalCenter: parent.horizontalCenter
    textFormat: Text.PlainText
    text: root.view === "details" ? "Lock Details" : (root.view === "reset" ? "Factory Reset" : (root.view === "power" ? "Power Mode" : "Duo Settings"))
    color: Commons.Color.lock.text
    font.family: Style.font.family
    font.pixelSize: Math.round(Style.font.heading * 1.7)
    font.bold: true
  }

  Rectangle {
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.topMargin: 16
    anchors.rightMargin: 16
    width: 96
    height: 44
    radius: 10
    color: Commons.Color.lock.background
    border.width: 1
    border.color: Commons.Color.muted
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

  Column {
    anchors.top: parent.top
    anchors.topMargin: 76
    anchors.horizontalCenter: parent.horizontalCenter
    width: 760
    spacing: 8

    // ---- Main view: summaries + pattern pad ----
    Row {
      width: parent.width
      spacing: 28
      visible: root.view === "main"

      Column {
        width: 300
        spacing: 12

        Text {
          textFormat: Text.PlainText
          text: "Lock"
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }

        SummaryRow { label: "Hide lines"; value: root.patternInvisible ? "On" : "Off" }
        SummaryRow { label: "Suspend after"; value: root.suspendAfter + "s" }
        SummaryRow { label: "Idle lock"; value: root.idleLock + "s" }
        SummaryRow { label: "Screensaver"; value: root.idleScreensaver + "s" }

        Rectangle {
          width: 300
          height: 46
          radius: 10
          color: Commons.Color.lock.background
          border.width: 1
          border.color: Commons.Color.muted
          Text {
            anchors.centerIn: parent
            text: "Lock details ›"
            color: Commons.Color.lock.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          MouseArea {
            anchors.fill: parent
            onClicked: root.view = "details"
          }
        }

        Text {
          textFormat: Text.PlainText
          text: "Power"
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }

        SummaryRow { label: "Mode"; value: root.govMode }

        Rectangle {
          width: 300
          height: 46
          radius: 10
          color: Commons.Color.lock.background
          border.width: 1
          border.color: Commons.Color.muted
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Power mode ›"
            color: Commons.Color.lock.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          MouseArea {
            anchors.fill: parent
            onClicked: root.view = "power"
          }
        }

        Item { width: 1; height: 12 }

        Rectangle {
          width: 300
          height: 46
          radius: 10
          color: Commons.Color.lock.background
          border.width: 1
          border.color: Commons.Color.lock.borderError
          Text {
            anchors.centerIn: parent
            text: "Factory reset…"
            color: Commons.Color.lock.textError
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          MouseArea {
            anchors.fill: parent
            onClicked: {
              root.resetArmed = false
              root.view = "reset"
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

      Column {
        width: 432
        spacing: 8

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "Unlock pattern"
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: root.changeStep === 1 ? "1) Draw the current pattern"
            : (root.changeStep === 2 ? "2) Draw the new pattern (twice)" : "Pattern changed")
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
        }

        Item {
          width: 420
          height: 380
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
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.changeStep === 3
          Rectangle {
            width: 220
            height: 44
            radius: 10
            color: Commons.Color.lock.background
            border.width: 1
            border.color: Commons.Color.muted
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
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "Wrong attempts count."
          color: Commons.Color.lock.text
          opacity: 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
        }
      }
    }

    // ---- Lock details view ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 460
      spacing: 14
      visible: root.view === "details"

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
        text: "Changes save immediately."
        color: Commons.Color.lock.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }
    }

    // ---- Power view ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 460
      spacing: 14
      visible: root.view === "power"

      SummaryRow { label: "Mode"; value: root.govMode }

      Rectangle {
        width: parent.width
        height: 44
        radius: 10
        color: root.govMode === "performance" ? Commons.Color.accent : Commons.Color.lock.background
        border.width: 1
        border.color: Commons.Color.muted
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Performance"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }
        MouseArea {
          anchors.fill: parent
          onClicked: root.setGov("performance")
        }
      }

      Rectangle {
        width: parent.width
        height: 44
        radius: 10
        color: root.govMode === "balanced" ? Commons.Color.accent : Commons.Color.lock.background
        border.width: 1
        border.color: Commons.Color.muted
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Balanced"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }
        MouseArea {
          anchors.fill: parent
          onClicked: root.setGov("balanced")
        }
      }

      Rectangle {
        width: parent.width
        height: 44
        radius: 10
        color: root.govMode === "powersave" ? Commons.Color.accent : Commons.Color.lock.background
        border.width: 1
        border.color: Commons.Color.muted
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "Powersave"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }
        MouseArea {
          anchors.fill: parent
          onClicked: root.setGov("powersave")
        }
      }

      Text {
        textFormat: Text.PlainText
        text: "Changes save immediately. Performance is applied at boot by default."
        color: Commons.Color.lock.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.bold: true
      }
    }

    // ---- Factory reset view (separate screen, danger-red button) ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 520
      spacing: 14
      visible: root.view === "reset"

      Text {
        textFormat: Text.PlainText
        text: "This deletes the unlock pattern and restores lock settings to defaults. Your files and apps are kept."
        wrapMode: Text.Wrap
        width: parent.width
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }

      Rectangle {
        width: parent.width
        height: 104
        radius: 10
        color: Commons.Color.lock.background
        border.width: 2
        border.color: Commons.Color.lock.borderError
        Text {
          anchors.fill: parent
          anchors.margins: 12
          wrapMode: Text.Wrap
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: "Warning: after reset, the next lock will let anyone holding the device set a new pattern. Only reset when you are sure."
          color: Commons.Color.lock.textError
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }
      }

      Rectangle {
        width: 380
        height: 52
        radius: 10
        anchors.horizontalCenter: parent.horizontalCenter
        color: root.resetArmed ? Commons.Color.lock.borderError : Commons.Color.lock.background
        border.width: 2
        border.color: Commons.Color.lock.borderError
        Text {
          anchors.centerIn: parent
          text: root.resetArmed ? "Tap again to confirm reset" : "Reset lock settings & pattern"
          color: root.resetArmed ? "#ffffff" : Commons.Color.lock.textError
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
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.actionText
        color: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }
    }
  }
}
