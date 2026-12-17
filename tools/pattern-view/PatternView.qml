import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property string statusText: "Draw pattern"
  property bool setMode: false
  property string firstPattern: ""
  property bool busy: false
  property int lockedSeconds: 0
  property var selected: []
  property real pointerX: 0
  property real pointerY: 0
  property bool drawing: false
  property string pendingOp: ""
  property bool inputEnabled: true
  property string subText: ""
  property bool linesHidden: false
  property bool recoveryMode: false
  property bool changeMode: false
  property string changeCurrent: ""
  property string lastSubmitted: ""

  signal wakeRequested()
  signal activity()

  property double lastActivityAt: 0

  function noteActivity() {
    var now = Date.now()
    if (now - lastActivityAt < 800) return
    lastActivityAt = now
    activity()
  }

  function applyLockConf() {
    var lines = lockConfView.text().split("\n")
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim()
      if (line.indexOf("pattern_invisible=") === 0) {
        var value = line.substring("pattern_invisible=".length).trim()
        linesHidden = (value === "1" || value === "true")
      }
    }
  }

  readonly property real padSize: Math.min(width, height) * 0.50
  readonly property real step: padSize / 2
  readonly property real originX: (width - padSize) / 2
  readonly property real originY: (height - padSize) / 2
  readonly property int dotRadius: Math.round(padSize * 0.045)
  readonly property int hitRadius: Math.round(padSize * 0.18)
  readonly property color accent: Commons.Color.lock.borderActive
  readonly property color idleDot: Commons.Color.lock.placeholder
  readonly property color errorColor: Commons.Color.lock.textError
  readonly property color okColor: Commons.Color.accent

  signal verified(bool ok)

  onInputEnabledChanged: {
    if (!inputEnabled) resetInput()
  }

  onVisibleChanged: {
    if (visible) request({ op: "status" })
  }

  // Pre-spawn the pattern client at shell load: the first status
  // request otherwise paid a ~13 s cold Python+daemon start right
  // at lock-engage (observed 2026-12-11/12).
  Component.onCompleted: client.running = true

  function resetInput() {
    selected = []
    drawing = false
    pointerX = 0
    pointerY = 0
    firstPattern = ""
    statusText = changeMode ? "Draw the new pattern" : (setMode ? "Set a new pattern" : "Draw pattern")
    schedulePaint()
  }

  function dotCenter(index) {
    var r = Math.floor(index / 3)
    var c = index % 3
    return { x: originX + c * step, y: originY + r * step }
  }

  function isAdjacentToLast(index) {
    if (selected.length === 0) return true
    var last = selected[selected.length - 1]
    var dr = Math.abs(Math.floor(index / 3) - Math.floor(last / 3))
    var dc = Math.abs((index % 3) - (last % 3))
    return dr <= 1 && dc <= 1
  }

  function nearestDot(x, y) {
    var best = -1
    var bestD = hitRadius
    for (var i = 0; i < 9; i++) {
      if (!isAdjacentToLast(i)) continue
      var p = dotCenter(i)
      var dx = x - p.x
      var dy = y - p.y
      var d = Math.sqrt(dx * dx + dy * dy)
      if (d < bestD) { bestD = d; best = i }
    }
    return best
  }

  function nearestUnselected(x, y) {
    var best = -1
    var bestD = 1e9
    for (var i = 0; i < 9; i++) {
      if (selected.indexOf(i) !== -1 || !isAdjacentToLast(i)) continue
      var p = dotCenter(i)
      var dx = x - p.x
      var dy = y - p.y
      var d = Math.sqrt(dx * dx + dy * dy)
      if (d < bestD) { bestD = d; best = i }
    }
    return best >= 0 ? dotCenter(best) : { x: -1, y: -1 }
  }

  function beginDraw(x, y) {
    if (lockedSeconds > 0 || busy) return
    drawing = true
    selected = []
    pointerX = x
    pointerY = y
    addPoint(x, y)
  }

  function addPoint(x, y) {
    pointerX = x
    pointerY = y
    var i = nearestDot(x, y)
    if (i >= 0 && selected.indexOf(i) === -1) {
      var next = selected.slice()
      if (next.length > 0) {
        var from = dotCenter(next[next.length - 1])
        var to = dotCenter(i)
        var dx = to.x - from.x
        var dy = to.y - from.y
        var len2 = dx * dx + dy * dy
        var mids = []
        for (var k = 0; k < 9; k++) {
          if (k === i || selected.indexOf(k) !== -1) continue
          var c = dotCenter(k)
          var t = ((c.x - from.x) * dx + (c.y - from.y) * dy) / len2
          if (t <= 0 || t >= 1) continue
          var projX = from.x + dx * t
          var projY = from.y + dy * t
          var dist = Math.sqrt((c.x - projX) * (c.x - projX) + (c.y - projY) * (c.y - projY))
          if (dist < step * 0.5) mids.push({ k: k, t: t })
        }
        mids.sort(function(a, b) { return a.t - b.t })
        for (var m = 0; m < mids.length; m++) {
          if (next.indexOf(mids[m].k) === -1) next.push(mids[m].k)
        }
      }
      next.push(i)
      selected = next
      if (setMode || changeMode) statusText = selected.length + " dots"
    }
    schedulePaint()
  }

  function endDraw() {
    if (!drawing) return
    drawing = false
    schedulePaint()
    if ((setMode || changeMode) && selected.length < 6) {
      statusText = "Use 6+ dots"
      clearLater.start()
      return
    }
    if (selected.length < 4) {
      statusText = "Use 4+ dots"
      clearLater.start()
      return
    }
    var seq = selected.map(function (i) { return i + 1 }).join("-")
    submit(seq)
  }

  function submit(seq) {
    subText = ""
    lastSubmitted = seq
    if (changeMode) {
      if (firstPattern === "") {
        firstPattern = seq
        statusText = "Draw it again"
        clearLater.start()
        return
      }
      if (firstPattern !== seq) {
        firstPattern = ""
        statusText = "Mismatch, start over"
        clearLater.start()
        return
      }
      request({ op: "change", current: changeCurrent, pattern: seq })
      return
    }
    if (setMode) {
      if (firstPattern === "") {
        firstPattern = seq
        statusText = "Draw it again"
        clearLater.start()
        return
      }
      if (firstPattern !== seq) {
        firstPattern = ""
        statusText = "Mismatch, start over"
        clearLater.start()
        return
      }
      request({ op: "set", pattern: seq })
      return
    }
    request({ op: "verify", pattern: seq })
  }

  function request(payload) {
    pendingOp = payload.op
    busy = payload.op !== "status"
    var data = JSON.stringify(payload) + "\n"
    if (client.running) {
      client.write(data)
    } else {
      client.pendingPayload = data
      client.running = true
    }
  }

  function handleReply(line) {
    var reply = ({} )
    try { reply = JSON.parse(line) } catch (e) { busy = false; return }
    busy = false
    if (pendingOp === "status") {
      if (reply.pattern === false) {
        setMode = true
        statusText = "Set a new pattern"
      } else {
        setMode = false
        statusText = "Draw pattern"
      }
      if (reply.locked > 0) {
        lockedSeconds = reply.locked
        statusText = "Locked " + reply.locked + "s"
        lockTimer.start()
        return
      }
      var prevFails = reply.prev_fails || 0
      subText = (!setMode && prevFails > 0) ? ("Wrong attempts before unlock: " + prevFails) : ""
      return
    } else if (pendingOp === "set") {
      if (reply.ok) {
        setMode = false
        firstPattern = ""
        statusText = "Pattern set"
        verified(true)
      } else {
        statusText = "Set failed"
      }
    } else if (pendingOp === "change") {
      if (reply.ok) {
        changeMode = false
        firstPattern = ""
        statusText = "Pattern changed"
        verified(true)
      } else if (reply.locked) {
        lockedSeconds = reply.locked
        statusText = "Locked " + reply.locked + "s"
        lockTimer.start()
      } else if (reply.remaining !== undefined) {
        statusText = "Wrong current (left " + reply.remaining + ")"
      } else if (reply.error) {
          statusText = "Error: " + reply.error
      } else {
        statusText = "Error"
      }
    } else if (pendingOp === "verify") {
      if (reply.ok) {
        statusText = "OK"
        verified(true)
      } else if (reply.locked) {
        lockedSeconds = reply.locked
        statusText = "Locked " + reply.locked + "s"
        lockTimer.start()
      } else if (reply.remaining !== undefined) {
        statusText = "Wrong (left " + reply.remaining + ")"
      } else if (reply.no_pattern) {
        setMode = true
        statusText = "Set a new pattern"
      } else {
        statusText = "Error"
      }
    }
    clearLater.start()
  }

  Timer {
    id: clearLater
    interval: 1200
    onTriggered: {
      selected = []
      drawing = false
      schedulePaint()
      if (lockedSeconds <= 0 && !setMode && !changeMode) statusText = "Draw pattern"
      if (setMode && firstPattern === "") statusText = "Set a new pattern"
      if (changeMode && firstPattern === "") statusText = "Draw the new pattern"
    }
  }

  Timer {
    id: lockTimer
    interval: 1000
    repeat: true
    onTriggered: {
      if (lockedSeconds > 0) {
        lockedSeconds -= 1
        statusText = "Locked " + lockedSeconds + "s"
        if (lockedSeconds === 0) {
          lockTimer.stop()
          statusText = "Draw pattern"
        }
      }
    }
  }

  Process {
    id: client
    command: ["/usr/local/bin/duo-pattern-client"]
    stdinEnabled: true
    property string pendingPayload: ""
    stdout: SplitParser {
      onRead: function (line) { root.handleReply(line) }
    }
    onRunningChanged: {
      if (running && pendingPayload !== "") {
        write(pendingPayload + "\n")
        pendingPayload = ""
      }
    }
    onExited: {
      if (root.busy) { root.busy = false }
    }
  }

  FileView {
    id: lockConfView
    path: Quickshell.env("HOME") + "/.config/duo/lock.conf"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyLockConf()
    onLoadFailed: root.linesHidden = false
    onFileChanged: reload()
  }

  Timer {
    id: paintThrottle
    interval: 16
    onTriggered: path.requestPaint()
  }

  function schedulePaint() {
    if (!paintThrottle.running) paintThrottle.start()
  }

  // Opaque background: the lock surface is transparent by default, so
  // without this the deck (layer shell under the lock) shows through
  // around the dots.
  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background
  }

  Canvas {
    id: path
    renderStrategy: Canvas.Immediate
    anchors.fill: parent
    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      ctx.lineWidth = Math.max(4, padSize * 0.025)
      ctx.strokeStyle = root.accent
      ctx.lineCap = "round"
      if (root.selected.length > 0 && !root.linesHidden) {
        ctx.beginPath()
        for (var i = 0; i < root.selected.length; i++) {
          var p = root.dotCenter(root.selected[i])
          if (i === 0) ctx.moveTo(p.x, p.y)
          else ctx.lineTo(p.x, p.y)
        }
        ctx.stroke()
        if (root.drawing && root.selected.length > 0) {
          var last = root.dotCenter(root.selected[root.selected.length - 1])
          var moved = Math.sqrt((root.pointerX - last.x) * (root.pointerX - last.x)
                                + (root.pointerY - last.y) * (root.pointerY - last.y))
          if (moved > root.padSize * 0.18) {
            var target = root.nearestUnselected(root.pointerX, root.pointerY)
            if (target.x >= 0) {
              ctx.save()
              ctx.globalAlpha = 0.45
              ctx.beginPath()
              ctx.moveTo(last.x, last.y)
              ctx.lineTo(target.x, target.y)
              ctx.stroke()
              ctx.restore()
            }
          }
        }
      }
    }
  }

  Repeater {
    model: 9
    delegate: Rectangle {
      required property int index
      readonly property var c: root.dotCenter(index)
      readonly property bool active: root.selected.indexOf(index) !== -1
      x: c.x - root.dotRadius
      y: c.y - root.dotRadius
      width: root.dotRadius * 2
      height: root.dotRadius * 2
      radius: root.dotRadius
      color: active ? root.accent : root.idleDot
      antialiasing: true
    }
  }

  Text {
    id: statusLabel
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.top
    anchors.topMargin: Math.round(padSize * 0.06)
    color: root.statusText === "OK" || root.statusText === "Pattern set"
      ? root.okColor
      : (root.lockedSeconds > 0 || root.statusText.indexOf("Wrong") === 0
         || root.statusText.indexOf("Mismatch") === 0 ? root.errorColor : Commons.Color.lock.text)
    font.pixelSize: Math.round(padSize * 0.075)
    font.bold: true
    text: root.statusText
  }

  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: statusLabel.bottom
    anchors.topMargin: Math.round(padSize * 0.02)
    color: root.errorColor
    font.pixelSize: Math.round(padSize * 0.055)
    font.bold: true
    visible: text.length > 0
    text: root.subText
  }

  Text {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: Math.round(padSize * 0.08)
    anchors.bottomMargin: Math.round(padSize * 0.08)
    color: root.errorColor
    font.pixelSize: Math.round(padSize * 0.06)
    font.bold: true
    visible: root.recoveryMode
    text: "RECOVERY"
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: false
    onPressed: function (mouse) {
      if (!root.inputEnabled) root.wakeRequested()
      root.noteActivity()
      root.beginDraw(mouse.x, mouse.y)
    }
    onPositionChanged: function (mouse) {
      if (root.drawing) {
        root.noteActivity()
        root.addPoint(mouse.x, mouse.y)
      }
    }
    onReleased: function (mouse) { root.noteActivity(); root.endDraw() }
  }
}
