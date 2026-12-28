pragma Singleton
import QtQuick
import Quickshell.Io
import qs.Commons as Commons

Item {
  id: root
  property int clients: 0
  property int activityClients: 0
  property var sample: ({})
  property var rankings: ({})
  property string preferredInterface: ""
  property bool unavailable: false
  property bool activityUnavailable: false
  property int quickExits: 0
  property int activityQuickExits: 0
  property real startedAt: 0
  property real activityStartedAt: 0
  readonly property string collector: localPath(Qt.resolvedUrl("collector.py"))
  // One shared three-minute buffer across all monitor instances. No disk writes.
  property var history: []

  readonly property var themeColors: {
    const colors = ({})
    for (const line of themeFile.text.split("\n")) {
      const match = line.match(/^\s*([\w-]+)\s*=\s*["']?(#[0-9a-f]{6})(?=["'\s]*($|#))/i)
      if (match) colors[match[1]] = match[2]
    }
    return colors
  }
  readonly property color cpuColor: Commons.Color.accent
  readonly property color ramColor: themeColors.magenta || themeColors.color5 || "#cba6e8"
  readonly property color downloadColor: themeColors.bright_cyan || themeColors.cyan || themeColors.color6 || "#8dd8e6"
  readonly property color uploadColor: themeColors.green || themeColors.color2 || "#a6d994"
  // Severity colors stay distinct even in themes whose warning/accent hues collide.
  readonly property color lowColor: "#70d6a0"
  readonly property color warmColor: "#f2bc66"
  readonly property color highColor: "#ff7c86"

  Commons.WatchedFile {
    id: themeFile
    path: Commons.Color.currentThemePath + "/colors.toml"
  }

  function localPath(url) {
    return decodeURIComponent(String(url).replace(/^(?:file|qs):\/\//, ""))
  }

  function parseLine(line) {
    try {
      const parsed = JSON.parse(line)
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : null
    } catch (error) {
      return null
    }
  }

  function accept(line) {
    const next = parseLine(line)
    if (!next) return
    const samples = history
    if (next.gap && samples.length) samples.push(null)
    samples.push(next)
    if (samples.length > 90) samples.splice(0, samples.length - 90)
    historyChanged()
    sample = next
    unavailable = false
    quickExits = 0
  }

  function acceptRankings(line) {
    if (root.activityClients <= 0) return
    const next = parseLine(line)
    if (!next) return
    rankings = next
    activityUnavailable = false
    activityQuickExits = 0
  }

  function retryDelay(exits) {
    return Math.min(30000, 1000 * Math.pow(2, Math.max(0, exits - 1)))
  }

  function stopOverview() {
    overviewProcess.running = false
    overviewRestart.stop()
    sample = ({})
    unavailable = false
    quickExits = 0
  }

  function stopActivity() {
    activityProcess.running = false
    activityRestart.stop()
    rankings = ({})
    activityUnavailable = false
    activityQuickExits = 0
  }

  function restartOverview(delay) {
    if (root.clients <= 0) return
    overviewProcess.running = false
    overviewRestart.interval = delay
    overviewRestart.start()
  }

  onClientsChanged: {
    if (clients > 0) {
      if (!overviewProcess.running) overviewProcess.running = true
    } else {
      stopOverview()
    }
  }
  onActivityClientsChanged: {
    if (activityClients > 0) {
      if (!activityProcess.running) activityProcess.running = true
    } else {
      stopActivity()
    }
  }
  onPreferredInterfaceChanged: restartOverview(80)

  Process {
    id: overviewProcess
    command: ["python3", "-B", root.collector].concat(root.preferredInterface.length ? ["--interface", root.preferredInterface] : [])
    running: false
    stdout: SplitParser { onRead: line => root.accept(line) }
    onRunningChanged: if (running) root.startedAt = Date.now()
    onExited: {
      if (root.clients <= 0) return
      root.sample = ({})
      root.unavailable = true
      root.quickExits = Date.now() - root.startedAt < 1000 ? root.quickExits + 1 : 0
      overviewRestart.interval = root.retryDelay(root.quickExits)
      overviewRestart.start()
    }
  }

  Timer {
    id: overviewRestart
    repeat: false
    interval: 1000
    onTriggered: if (root.clients > 0) {
      root.startedAt = Date.now()
      overviewProcess.running = true
    }
  }

  Process {
    id: activityProcess
    command: ["python3", "-B", root.collector, "activity"]
    running: false
    stdout: SplitParser { onRead: line => root.acceptRankings(line) }
    onRunningChanged: if (running) root.activityStartedAt = Date.now()
    onExited: {
      if (root.activityClients <= 0) return
      root.rankings = ({})
      root.activityUnavailable = true
      root.activityQuickExits = Date.now() - root.activityStartedAt < 1000 ? root.activityQuickExits + 1 : 0
      activityRestart.interval = root.retryDelay(root.activityQuickExits)
      activityRestart.start()
    }
  }

  Timer {
    id: activityRestart
    repeat: false
    interval: 1000
    onTriggered: if (root.activityClients > 0) {
      root.activityStartedAt = Date.now()
      activityProcess.running = true
    }
  }
}
