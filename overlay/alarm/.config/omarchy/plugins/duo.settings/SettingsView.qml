import QtQuick
import QtQuick.Effects
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  signal closeRequested()

  property string view: "lock"
  property int suspendAfter: 300
  property bool patternInvisible: false
  property int idleLock: 300
  property int idleScreensaver: 150
  property string govMode: "performance"
  property bool govStopSilent: false
  property bool btnStopSilent: false
  property bool pinsStopSilent: false
  property int changeStep: 1
  property bool resetArmed: false
  property var pinnedIds: []
  property var appRows: []
  property var btnData: ({})
  property var btnCatalog: []
  property string btnLayer: "plain"
  property string btnSelected: ""
  property int presetIdx: 0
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
  function reloadPins() {
    if (pinsProc.running) { root.pinsStopSilent = true; pinsProc.running = false }
    pinsProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-pins-config", "get"]
    pinsProc.running = true
  }
  function togglePin(id) {
    if (pinsProc.running) { root.pinsStopSilent = true; pinsProc.running = false }
    pinsProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-pins-config", "toggle", id]
    pinsProc.running = true
  }
  function rebuildApps() {
    var rows = [
      { id: "builtin:terminal", name: "Terminal", icon: "", glyph: String.fromCodePoint(0xf018d) },
      { id: "builtin:agent", name: "Agent", icon: "", glyph: String.fromCodePoint(0xf06a9) },
    ]
    var seen = {}
    var apps = DesktopEntries.applications.values
    for (var i = 0; i < apps.length; i++) {
      var e = apps[i]
      if (!e || !e.id || e.noDisplay || seen[e.id]) continue
      seen[e.id] = true
      rows.push({ id: e.id, name: e.name || e.id, icon: e.icon || "", glyph: "" })
    }
    rows.sort(function (a, b) {
      var ab = a.id.indexOf("builtin:") === 0 ? 0 : 1
      var bb = b.id.indexOf("builtin:") === 0 ? 0 : 1
      if (ab !== bb) return ab - bb
      return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1
    })
    root.appRows = rows
  }
  function reloadButtons() {
    if (btnGetProc.running) { root.btnStopSilent = true; btnGetProc.running = false }
    btnGetProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-buttons-config", "get"]
    btnGetProc.running = true
  }
  function loadCatalog() {
    if (catalogProc.running) catalogProc.running = false
    catalogProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-buttons-config", "catalog"]
    catalogProc.running = true
  }
  function selectButton(btn) {
    root.btnSelected = btn
    var layerData = root.btnData[root.btnLayer] || {}
    var entry = layerData[btn]
    root.presetIdx = 0
    if (entry && entry.action) {
      for (var i = 0; i < root.btnCatalog.length; i++) {
        var p = root.btnCatalog[i]
        if (p.kind === entry.action[0] && JSON.stringify(p.payload) === JSON.stringify(entry.action[1])) {
          root.presetIdx = i
          break
        }
      }
    }
  }
  function applyButton() {
    if (root.btnCatalog.length === 0 || root.btnSelected === "") return
    if (btnSetProc.running) btnSetProc.running = false
    btnSetProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-buttons-config", "set", root.btnLayer, root.btnSelected, root.btnCatalog[root.presetIdx].name]
    btnSetProc.running = true
  }
  function resetButton() {
    if (btnSetProc.running) btnSetProc.running = false
    btnSetProc.command = [Quickshell.env("HOME") + "/.local/bin/duo-buttons-config", "reset", root.btnLayer, root.btnSelected]
    btnSetProc.running = true
  }
  function fmtAction(a) {
    if (!a) return "—"
    var k = a[0], p = a[1]
    if (k === "tap" || k === "hold") return p.join("+") + (k === "hold" ? " (hold)" : "")
    if (k === "cmd") return p.join(" ")
    return "—"
  }

  onVisibleChanged: if (visible) { reloadCfg(); reloadGov(); reloadPins(); reloadButtons() }
  Component.onCompleted: { reloadCfg(); reloadGov(); reloadPins(); reloadButtons(); loadCatalog(); rebuildApps() }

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
    id: pinsProc
    stdinEnabled: false
    stdout: SplitParser {
      onRead: function (line) {
        try { root.pinnedIds = JSON.parse(line) } catch (e) {}
      }
    }
    onExited: function (exitCode) {
      if (root.pinsStopSilent) root.pinsStopSilent = false
      else if (exitCode !== 0) root.actionText = "duo-pins-config failed (" + exitCode + ")"
    }
  }

  Process {
    id: btnGetProc
    stdinEnabled: false
    stdout: SplitParser {
      onRead: function (line) {
        try { root.btnData = JSON.parse(line) } catch (e) {}
      }
    }
    onExited: function (exitCode) {
      if (root.btnStopSilent) root.btnStopSilent = false
      else if (exitCode !== 0) root.actionText = "duo-buttons-config failed (" + exitCode + ")"
    }
  }

  Process {
    id: btnSetProc
    stdinEnabled: false
    onExited: function (exitCode) {
      if (exitCode !== 0) {
        root.actionText = "duo-buttons-config failed (" + exitCode + ")"
      } else {
        root.actionText = "Saved."
        root.reloadButtons()
      }
    }
  }

  Process {
    id: catalogProc
    stdinEnabled: false
    stdout: SplitParser {
      onRead: function (line) {
        try { root.btnCatalog = JSON.parse(line) } catch (e) {}
      }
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
        height: 48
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
        width: 110
        height: 48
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
        height: 48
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

  Rectangle {
    anchors.top: parent.top
    anchors.topMargin: 92
    anchors.horizontalCenter: parent.horizontalCenter
    width: 1160
    height: 72
    radius: 14
    color: Commons.Color.lock.background
    border.width: 1
    border.color: Commons.Color.muted

    Row {
      anchors.fill: parent
      spacing: 0

      Repeater {
        model: [
          { v: "lock", icon: "icons/lock.svg" },
          { v: "pattern", icon: "icons/grid-3x3.svg" },
          { v: "performance", icon: "icons/gauge.svg" },
          { v: "reset", icon: "icons/trash-2.svg" },
          { v: "shortcuts", icon: "icons/layout-grid.svg" },
          { v: "buttons", icon: "icons/gamepad-2.svg" },
        ]
        delegate: Rectangle {
          required property var modelData
          width: parent.width / 6
          height: parent.height
          color: "transparent"
          Image {
            id: tabIcon
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -4
            width: 44
            height: 44
            source: modelData.icon
            visible: false
          }
          MultiEffect {
            anchors.fill: tabIcon
            source: tabIcon
            colorization: 1.0
            colorizationColor: root.view === modelData.v ? Commons.Color.accent : Commons.Color.lock.text
          }
          Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            anchors.horizontalCenter: parent.horizontalCenter
            width: 64
            height: 4
            radius: 2
            color: Commons.Color.accent
            visible: root.view === modelData.v
          }
          MouseArea {
            anchors.fill: parent
            onClicked: root.view = modelData.v
          }
        }
      }
    }
  }

  Column {
    anchors.top: parent.top
    anchors.topMargin: 176
    anchors.horizontalCenter: parent.horizontalCenter
    width: 1200
    spacing: 8

    // ---- Main view: summaries + pattern pad ----
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 40
      visible: root.view === "lock" || root.view === "pattern"

      Flickable {
        width: 540
        height: 640
        visible: root.view === "lock"
        contentHeight: lockCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AlwaysOn
          width: 14
        }

        Column {
          id: lockCol
          width: parent.width - 20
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

        Item { width: 1; height: 8 }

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

      Column {
        width: 620
        visible: root.view === "pattern"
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


    // ---- Power view ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 640
      spacing: 14
      visible: root.view === "performance"

      SummaryRow { label: "Mode"; value: root.govMode }

      Rectangle {
        width: parent.width
        height: 52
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
        height: 52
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
        height: 52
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
      width: 640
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
        height: warnText.implicitHeight + 28
        radius: 10
        color: Commons.Color.lock.background
        border.width: 2
        border.color: Commons.Color.lock.borderError
        Text {
          id: warnText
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

    // ---- Shortcuts view ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 1160
      spacing: 14
      visible: root.view === "shortcuts"

      Text {
        textFormat: Text.PlainText
        text: "Pinned apps appear as tiles on the deck (max 6)."
        color: Commons.Color.lock.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
      }

      Flickable {
        width: parent.width
        height: 560
        contentHeight: appsCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
          width: 14
        }

        Column {
          id: appsCol
          width: parent.width
          spacing: 8

          Repeater {
            model: root.appRows
            delegate: Row {
              required property var modelData
              property bool pinned: root.pinnedIds.indexOf(modelData.id) >= 0
              width: 1160
              height: 56
              spacing: 14

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 48
                height: 48
                radius: 10
                color: pinned ? Commons.Color.accent : Commons.Color.lock.background
                border.width: 1
                border.color: Commons.Color.muted
                Image {
                  id: pinIcon
                  anchors.centerIn: parent
                  width: 26
                  height: 26
                  source: pinned ? "icons/pin.svg" : "icons/pin-off.svg"
                  visible: false
                }
                MultiEffect {
                  anchors.fill: pinIcon
                  source: pinIcon
                  colorization: 1.0
                  colorizationColor: pinned ? "#ffffff" : Commons.Color.lock.text
                }
                MouseArea {
                  anchors.fill: parent
                  onClicked: root.togglePin(modelData.id)
                }
              }
              Image {
                id: appIconImg
                width: 40
                height: 40
                anchors.verticalCenter: parent.verticalCenter
                source: modelData.icon ? "image://icon/" + modelData.icon : ""
                visible: status === Image.Ready
              }
              Text {
                visible: !modelData.icon || appIconImg.status !== Image.Ready
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: modelData.glyph ? modelData.glyph : (modelData.name ? modelData.name.charAt(0).toUpperCase() : "?")
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 820
                textFormat: Text.PlainText
                text: modelData.name
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }

    // ---- Button settings view ----
    Column {
      anchors.horizontalCenter: parent.horizontalCenter
      width: 1160
      spacing: 14
      visible: root.view === "buttons"

      Row {
        spacing: 12
        Repeater {
          model: [
            { k: "plain", label: "Plain" },
            { k: "window", label: "Window" },
            { k: "move", label: "Move" },
            { k: "workspace", label: "Workspace" },
          ]
          delegate: Rectangle {
            required property var modelData
            width: 220
            height: 48
            radius: 10
            color: root.btnLayer === modelData.k ? Commons.Color.accent : Commons.Color.lock.background
            border.width: 1
            border.color: Commons.Color.muted
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: modelData.label
              color: Commons.Color.lock.text
              font.family: Style.font.family
              font.pixelSize: Style.font.heading
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              onClicked: { root.btnLayer = modelData.k; root.btnSelected = "" }
            }
          }
        }
      }

      Flickable {
        width: parent.width
        height: 340
        contentHeight: btnCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
          policy: ScrollBar.AsNeeded
          width: 14
        }

        Column {
          id: btnCol
          width: parent.width
          spacing: 8

          Repeater {
            model: ["B", "A", "X", "Y", "UP", "DOWN", "LEFT", "RIGHT", "START", "SELECT", "BACK", "L2", "R2"]
            delegate: Row {
              required property var modelData
              property var entry: (root.btnData[root.btnLayer] || {})[modelData] || null
              width: 1160
              height: 48
              spacing: 14

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 130
                textFormat: Text.PlainText
                text: modelData
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 640
                textFormat: Text.PlainText
                text: root.fmtAction(entry ? entry.action : null)
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                elide: Text.ElideRight
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: entry && entry.override
                text: "●"
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
              }
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 140
                height: 48
                radius: 10
                color: root.btnSelected === modelData ? Commons.Color.accent : Commons.Color.lock.background
                border.width: 1
                border.color: Commons.Color.muted
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "Edit"
                  color: Commons.Color.lock.text
                  font.family: Style.font.family
                  font.pixelSize: Style.font.heading
                  font.bold: true
                }
                MouseArea {
                  anchors.fill: parent
                  onClicked: root.selectButton(modelData)
                }
              }
            }
          }
        }
      }

      Row {
        spacing: 12
        visible: root.btnSelected !== ""

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.btnLayer + "." + root.btnSelected + ":"
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.heading
          font.bold: true
        }

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 460
          height: 48
          radius: 10
          color: Commons.Color.lock.background
          border.width: 1
          border.color: Commons.Color.muted
          Text {
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.btnCatalog.length > 0 ? root.btnCatalog[root.presetIdx].name : "…"
            color: Commons.Color.lock.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }
          MouseArea {
            anchors.fill: parent
            onClicked: if (root.btnCatalog.length > 0) root.presetIdx = (root.presetIdx + 1) % root.btnCatalog.length
          }
        }

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 130
          height: 48
          radius: 10
          color: Commons.Color.accent
          border.width: 1
          border.color: Commons.Color.muted
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Apply"
            color: Commons.Color.lock.text
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          MouseArea {
            anchors.fill: parent
            onClicked: root.applyButton()
          }
        }

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 160
          height: 48
          radius: 10
          color: Commons.Color.lock.background
          border.width: 1
          border.color: Commons.Color.muted
          visible: root.btnSelected !== "" && ((root.btnData[root.btnLayer] || {})[root.btnSelected] || {}).override
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Reset"
            color: Commons.Color.lock.textError
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          MouseArea {
            anchors.fill: parent
            onClicked: root.resetButton()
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
