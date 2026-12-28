import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as Pulse

BarWidget {
  id: root
  moduleName: "harbor-initiative.pulse"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var sample: Pulse.Sampler.sample
  property var history: Pulse.Sampler.history
  property string displayMode: setting("display", "Trace")
  property int cpuWarn: numberSetting("cpuWarn", 70, 1, 99)
  property int cpuCritical: numberSetting("cpuCritical", 90, 1, 100)
  property int ramWarn: numberSetting("ramWarn", 70, 1, 99)
  property int ramCritical: numberSetting("ramCritical", 90, 1, 100)
  property int tempWarnOffset: numberSetting("tempWarnOffset", 20, 0, 60)
  property int tempCriticalOffset: numberSetting("tempCriticalOffset", 10, 0, 60)
  property int processCount: numberSetting("processCount", 6, 3, 12)
  property string networkInterface: String(setting("networkInterface", "")).trim()
  property bool opened: false
  property string page: "overview"
  readonly property bool scanning: opened && page === "activity"
  readonly property bool traced: !vertical && displayMode === "Trace"
  readonly property bool numbered: !vertical && displayMode === "Numbers"
  readonly property bool metered: !vertical && displayMode === "Meters"
  readonly property bool compact: !vertical && displayMode === "Minimal"
  readonly property var mem: sample.memory || [0, 0, 0, 0]
  readonly property var ramPercent: ratio(mem[0], mem[1])
  readonly property int heatLevel: thermalLevel(sample.temp, sample.limit)
  readonly property int statusLevel: Math.max(resourceLevel("cpu", sample.cpu), resourceLevel("ram", ramPercent), heatLevel)
  property alias strings: catalog

  Translations { id: catalog; directory: Pulse.Sampler.localPath(Qt.resolvedUrl("i18n")) }

  Component.onCompleted: {
    Pulse.Sampler.clients++
    Pulse.Sampler.preferredInterface = networkInterface
  }
  onNetworkInterfaceChanged: Pulse.Sampler.preferredInterface = networkInterface
  Component.onDestruction: {
    if (scanning) Pulse.Sampler.activityClients--
    Pulse.Sampler.clients--
  }
  onScanningChanged: Pulse.Sampler.activityClients += scanning ? 1 : -1

  function open() { if (bar && !opened) { page = "overview"; opened = true } }
  function close() { opened = false }
  function toggle() { if (opened) close(); else open() }
  function showActivity() { open(); page = "activity" }
  function chooseDisplay(mode) {
    if (mode === displayMode) return
    const entry = Object.assign({}, settings, { id: moduleName, display: mode })
    settings = entry
    if (bar && bar.shell) bar.shell.updateEntryInline(moduleName, entry)
  }

  function valid(value) { return typeof value === "number" && Number.isFinite(value) }
  function numberSetting(name, fallback, minimum, maximum) {
    const value = Number(setting(name, fallback))
    return Number.isFinite(value) ? Math.max(minimum, Math.min(maximum, Math.round(value))) : fallback
  }
  function resourceLevel(series, value) {
    if (!valid(value)) return 0
    const percent = Math.round(value)
    const warning = series === "ram" ? ramWarn : cpuWarn
    const critical = Math.max(warning, series === "ram" ? ramCritical : cpuCritical)
    return percent >= critical ? 3 : percent >= warning ? 2 : 1
  }
  function resourceColor(series, value, neutral) {
    return levelColor(resourceLevel(series, value), neutral)
  }
  function levelColor(level, neutral) {
    return level === 3 ? Pulse.Sampler.highColor : level === 2 ? Pulse.Sampler.warmColor
      : level === 1 ? Pulse.Sampler.lowColor : neutral
  }
  function thermalLevel(temp, limit) {
    if (!valid(temp) || !valid(limit)) return 0
    const criticalOffset = Math.min(60, tempCriticalOffset)
    const warnOffset = Math.max(criticalOffset, Math.min(60, tempWarnOffset))
    return temp >= limit - criticalOffset ? 3 : temp >= limit - warnOffset ? 2 : 1
  }
  function thermalColor(level, neutral) { return levelColor(level, neutral) }
  function thermalPercent(temp, limit) {
    return valid(temp) && valid(limit) && limit > 0 ? Math.max(0, Math.min(100, temp / limit * 100)) : null
  }
  function clamp01(value) {
    return valid(value) ? Math.max(0, Math.min(1, value / 100)) : 0
  }
  function pct(value, decimals) {
    return valid(value) ? catalog.t("percent").arg(Commons.I18n.formatNumber(value, decimals || 0)) : "—"
  }
  function ratio(used, total) { return total > 0 ? 100 * used / total : null }
  function degrees(value) {
    return valid(value) ? catalog.t("temperature").arg(Commons.I18n.formatNumber(value)) : "—"
  }
  function bytes(value, rate, compact) {
    if (!valid(value)) return "—"
    const units = compact ? ["B", "K", "M", "G", "T"] : ["B", "KiB", "MiB", "GiB", "TiB"]
    let i = 0
    while (value >= 1024 && i < units.length - 1) { value /= 1024; i++ }
    const decimals = i > 0 && value !== Math.round(value) && (value < 10 || (rate && value < 100)) ? 1 : 0
    return Commons.I18n.formatNumber(value, decimals) + (compact ? "" : " ") + units[i] + (rate && !compact ? "/s" : "")
  }

  ShellIpc {
    target: "harbor-initiative.pulse"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function activity(): void { root.showActivity() }
  }

  component BarLabel: Text {
    textFormat: Text.PlainText
    font.family: button.fontFamily
    font.pixelSize: Math.max(Style.space(10), button.fontSize * 0.86)
    color: button.foreground
    renderType: Text.NativeRendering
  }

  component Thermometer: OpticalGlyph {
    width: Style.space(12)
    height: width
    text: root.heatLevel === 3 ? "󱃂" : root.heatLevel === 1 ? "󱃃" : "󰔏"
    fontFamily: button.fontFamily
    fontSize: button.fontSize
    paintedSize: Style.space(11)
    color: root.thermalColor(root.heatLevel, button.foreground)
  }

  component TraceStat: Column {
    id: traceStat
    required property string caption
    required property string series
    required property var value
    required property color tint
    readonly property color readingTint: root.resourceColor(series, value, tint)
    anchors.verticalCenter: parent.verticalCenter
    width: Math.max(Style.space(80), readout.implicitWidth)
    spacing: 0
    Row {
      id: readout
      spacing: Style.space(3)
      BarLabel { text: traceStat.caption }
      BarLabel { text: root.pct(traceStat.value); color: traceStat.readingTint; font.bold: true }
      Thermometer {
        visible: traceStat.series === "cpu" && root.valid(root.sample.temp)
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    Pulse.HistoryChart {
      width: parent.width
      height: Math.max(1, Math.min(Style.space(12), root.barSize - readout.implicitHeight - Style.space(3)))
      windowSize: 10
      samples: visible ? root.history : null
      series: traceStat.series
      ink: traceStat.readingTint
    }
  }

  component NumberStat: Row {
    id: numberStat
    required property string caption
    required property string value
    property color tint: button.foreground
    property real valueWidth: Style.space(31)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)
    BarLabel { text: numberStat.caption; opacity: 0.68 }
    BarLabel {
      text: numberStat.value
      width: numberStat.valueWidth
      horizontalAlignment: Text.AlignRight
      color: numberStat.tint
      font.bold: true
    }
  }

  component TemperatureReadout: Row {
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(3)
    Thermometer { anchors.verticalCenter: parent.verticalCenter }
    BarLabel {
      text: root.degrees(root.sample.temp)
      width: Math.max(implicitWidth, Style.space(35))
      horizontalAlignment: Text.AlignRight
      color: root.thermalColor(root.heatLevel, button.foreground)
      font.bold: true
    }
  }

  component Separator: Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: 1
    height: Style.space(14)
    color: Commons.Util.alpha(button.foreground, 0.32)
  }

  component Gauge: Column {
    id: gauge
    property string caption: ""
    property string glyph: ""
    property string value: "—"
    property var percent: null
    property color tint: button.foreground
    readonly property real fill: root.clamp01(percent)
    anchors.verticalCenter: parent.verticalCenter
    width: Style.space(68)
    spacing: Style.space(2)
    Item {
      width: parent.width
      height: Math.max(captionRow.implicitHeight, valueLabel.implicitHeight)
      Row {
        id: captionRow
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)
        BarLabel { visible: !gauge.glyph; text: gauge.caption; opacity: 0.68 }
        OpticalGlyph {
          visible: !!gauge.glyph
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(12)
          height: width
          text: gauge.glyph
          fontFamily: button.fontFamily
          fontSize: button.fontSize
          paintedSize: Style.space(11)
          color: gauge.tint
        }
      }
      BarLabel {
        id: valueLabel
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: gauge.value
        color: gauge.tint
        font.bold: true
      }
    }
    Row {
      id: segments
      width: parent.width
      height: Style.space(4)
      spacing: Style.space(2)
      Repeater {
        model: 10
        Rectangle {
          id: segment
          required property int index
          readonly property real fillFraction: Math.max(0, Math.min(1, gauge.fill * 10 - index))
          width: Math.max(0, (segments.width - segments.spacing * 9) / 10)
          height: segments.height
          radius: height / 2
          color: root.valid(gauge.percent) ? Commons.Util.alpha(button.foreground, 0.17) : "transparent"
          Rectangle {
            width: parent.width * segment.fillFraction
            height: parent.height
            radius: parent.radius
            color: gauge.tint
          }
        }
      }
    }
  }

  component MicroBar: Rectangle {
    id: microBar
    property var percent: null
    property color tint: button.foreground
    width: Style.space(28)
    height: Style.space(4)
    radius: height / 2
    color: root.valid(percent) ? Commons.Util.alpha(button.foreground, 0.17) : "transparent"
    Rectangle {
      width: parent.width * root.clamp01(microBar.percent)
      height: parent.height
      radius: parent.radius
      color: microBar.tint
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    hasVisualContent: true
    labelVisible: false
    fixedWidth: root.vertical ? root.barSize : strip.implicitWidth + Style.space(14)
    fixedHeight: root.vertical ? Style.bar.iconSlot : -1
    tooltipText: catalog.t("tooltipSummary")
      .arg(root.pct(root.sample.cpu))
      .arg(root.pct(root.ratio(root.mem[0], root.mem[1])))
      .arg(root.degrees(root.sample.temp))
    pressFeedbackButtons: Qt.LeftButton
    onPressed: mouseButton => { if (mouseButton === Qt.LeftButton) root.toggle() }

    Rectangle {
      visible: !root.vertical
      anchors.centerIn: parent
      width: strip.implicitWidth + Style.space(12)
      height: Math.min(parent.height, Math.max(Style.space(22), strip.implicitHeight + Style.space(4)))
      radius: Style.space(4)
      color: Commons.Util.alpha(Commons.Color.background, root.opened ? 0.94 : 0.84)
      border.color: Commons.Util.alpha(button.foreground, root.opened ? 0.48 : 0.22)
      border.width: 1
    }

    Row {
      id: strip
      anchors.centerIn: parent
      spacing: root.numbered ? Style.space(8) : Style.space(5)
      scale: button.pressScale
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      OpticalGlyph {
        visible: root.vertical || root.compact
        width: Style.space(14)
        height: width
        anchors.verticalCenter: parent.verticalCenter
        text: "󰓅"
        fontFamily: button.fontFamily
        fontSize: button.fontSize
        paintedSize: Style.space(12)
        color: root.levelColor(root.statusLevel, button.foreground)
      }

      TraceStat {
        visible: root.traced
        caption: catalog.t("cpu")
        series: "cpu"
        value: root.sample.cpu
        tint: Pulse.Sampler.cpuColor
      }
      TraceStat {
        visible: root.traced
        caption: catalog.t("ram")
        series: "ram"
        value: root.ramPercent
        tint: Pulse.Sampler.ramColor
      }
      Separator { visible: root.traced }
      Pulse.HistoryChart {
        visible: root.traced
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(96)
        height: Math.min(Style.space(21), root.barSize - Style.space(4))
        windowSize: 10
        series: "network"
        samples: visible ? root.history : null
        ink: Pulse.Sampler.downloadColor
        secondary: Pulse.Sampler.uploadColor
      }

      NumberStat {
        visible: root.numbered
        caption: catalog.t("cpu")
        value: root.pct(root.sample.cpu)
        tint: root.resourceColor("cpu", root.sample.cpu, button.foreground)
      }
      NumberStat {
        visible: root.numbered
        caption: catalog.t("ram")
        value: root.pct(root.ramPercent)
        tint: root.resourceColor("ram", root.ramPercent, button.foreground)
      }
      TemperatureReadout { visible: root.numbered }
      Separator { visible: root.numbered }
      Column {
        visible: root.numbered
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(92)
        spacing: 0
        BarLabel {
          text: "↓ " + root.bytes(root.sample.net ? root.sample.net[0] : null, true, false)
          color: Pulse.Sampler.downloadColor
          font.pixelSize: Math.max(Style.space(9), button.fontSize * 0.76)
          width: parent.width
          elide: Text.ElideRight
        }
        BarLabel {
          text: "↑ " + root.bytes(root.sample.net ? root.sample.net[1] : null, true, false)
          color: Pulse.Sampler.uploadColor
          font.pixelSize: Math.max(Style.space(9), button.fontSize * 0.76)
          width: parent.width
          elide: Text.ElideRight
        }
      }

      Gauge {
        visible: root.metered
        caption: catalog.t("cpu")
        value: root.pct(root.sample.cpu)
        percent: root.sample.cpu
        tint: root.resourceColor("cpu", root.sample.cpu, button.foreground)
      }
      Gauge {
        visible: root.metered
        caption: catalog.t("ram")
        value: root.pct(root.ramPercent)
        percent: root.ramPercent
        tint: root.resourceColor("ram", root.ramPercent, button.foreground)
      }
      Gauge {
        visible: root.metered
        glyph: root.heatLevel === 3 ? "󱃂" : root.heatLevel === 1 ? "󱃃" : "󰔏"
        value: root.degrees(root.sample.temp)
        percent: root.thermalPercent(root.sample.temp, root.sample.limit)
        tint: root.thermalColor(root.heatLevel, button.foreground)
        width: Style.space(58)
      }
      Separator { visible: root.metered }
      Pulse.HistoryChart {
        visible: root.metered
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(78)
        height: Math.min(Style.space(21), root.barSize - Style.space(4))
        windowSize: 10
        series: "network"
        samples: visible ? root.history : null
        ink: Pulse.Sampler.downloadColor
        secondary: Pulse.Sampler.uploadColor
      }

      Column {
        visible: root.compact
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)
        MicroBar {
          percent: root.sample.cpu
          tint: root.resourceColor("cpu", root.sample.cpu, button.foreground)
        }
        MicroBar {
          percent: root.ramPercent
          tint: root.resourceColor("ram", root.ramPercent, button.foreground)
        }
      }
    }
  }

  onOpenedChanged: if (opened) panel.active = true

  Loader {
    // Load on first use. Retain the PopupCard so its close animation can finish.
    id: panel
    active: false
    sourceComponent: Pulse.Dashboard { widget: root }
  }
}
