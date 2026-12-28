import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "." as Pulse

PopupCard {
  id: card
  required property Item widget
  readonly property var strings: widget.strings
  readonly property var latest: widget.sample
  readonly property var sample: review || latest
  readonly property var ram: sample.memory || [0, 0, 0, 0]
  readonly property int heatLevel: widget.thermalLevel(sample.temp, sample.limit)
  readonly property var temperatureRows: {
    if (Array.isArray(sample.temperatures) && sample.temperatures.length)
      return sample.temperatures
    return widget.valid(sample.temp) ? [{ label: sample.tempLabel || strings.t("cpuTemp"), temp: sample.temp, limit: sample.limit }] : []
  }
  readonly property string primaryTempLabel: temperatureRows.length ? temperatureRows[0].label : strings.t("cpuTemp")
  readonly property var secondaryTemperatureRows: temperatureRows.length > 1 ? temperatureRows.slice(1) : []
  property var review: null
  readonly property real reviewAge: review ? Math.max(0, Math.round(latest.stamp - review.stamp)) : 0
  readonly property real availableSeconds: {
    if (!Number.isFinite(latest.stamp)) return 0
    for (const point of widget.history)
      if (point) return Math.min(178, Math.floor(latest.stamp - point.stamp))
    return 0
  }
  readonly property bool advanced: widget.page === "activity"
  readonly property color ink: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  property bool byCpu: true
  property string processQuery: ""
  property var selectedProcess: null
  readonly property var activity: Pulse.Sampler.rankings
  readonly property var rows: {
    const source = (byCpu ? activity.cpu : activity.ram) || []
    const query = processQuery.trim().toLowerCase()
    const filtered = query
      ? source.filter(row => String(row[0]).includes(query) || String(row[1]).toLowerCase().includes(query))
      : source
    return filtered.slice(0, widget.processCount)
  }
  readonly property var selectedDetails: {
    if (!selectedProcess) return null
    return rows.find(row => row[0] === selectedProcess[0]) || null
  }

  anchorItem: widget
  bar: widget.bar
  owner: widget
  open: widget.opened
  contentWidth: fittedContentWidth(Style.space(412))
  contentHeight: fittedContentHeight(body.implicitHeight)

  onOpenChanged: if (!open) review = null
  onLatestChanged: if (review && (reviewAge > 178 || !widget.history.includes(review))) review = null

  function reviewAt(age) {
    if (age <= 0) { review = null; return }
    const target = latest.stamp - age
    for (let i = widget.history.length - 1; i >= 0; i--) {
      const point = widget.history[i]
      if (point && point.stamp <= target) { review = point; return }
    }
    review = widget.history.find(point => point) || null
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: card.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Muted: Label {
    opacity: 0.70
    font.pixelSize: Style.font.bodySmall
  }
  component Rule: Rectangle {
    width: parent.width
    height: Style.space(1)
    color: Commons.Util.alpha(card.ink, 0.18)
  }
  component Tab: Button {
    foreground: card.ink
    accent: card.accent
    focusable: true
    fontSize: Style.font.bodySmall
  }
  component Detail: RowLayout {
    width: parent.width
    property alias caption: caption.text
    property alias value: reading.text
    property alias hot: reading.color
    spacing: Style.space(8)
    Muted { id: caption; Layout.fillWidth: true }
    Label { id: reading; font.pixelSize: Style.font.bodySmall; font.bold: true }
  }
  component Metric: ColumnLayout {
    id: metric
    property alias caption: heading.text
    property alias value: display.text
    property alias note: description.text
    required property string series
    required property color tint
    property var percent: null
    property var livePercent: percent
    property color noteTint: card.ink
    Layout.fillWidth: true
    Layout.preferredWidth: 0
    spacing: Style.space(4)
    Muted { id: heading; Layout.fillWidth: true }
    Label {
      id: display
      Layout.fillWidth: true
      font.pixelSize: Style.font.title
      font.bold: true
      color: card.widget.resourceColor(metric.series, metric.percent, metric.tint)
    }
    Pulse.HistoryChart {
      Layout.fillWidth: true
      Layout.preferredHeight: Style.space(42)
      guide: true
      samples: card.open ? card.widget.history : null
      cursor: card.review
      series: metric.series
      ink: card.widget.resourceColor(metric.series, metric.percent, metric.tint)
    }
    Muted { id: description; Layout.fillWidth: true; color: metric.noteTint }
  }

  Flickable {
    id: scroll
    anchors.fill: parent
    contentWidth: width
    contentHeight: body.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    interactive: contentHeight > height
    Connections {
      target: card
      function onAdvancedChanged() { scroll.contentY = 0 }
    }

    Column {
      id: body
      width: parent.width
      spacing: Style.space(9)

      RowLayout {
        width: parent.width
        spacing: Style.space(4)
        Label {
          text: card.strings.t("title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
          Layout.fillWidth: true
        }
        Tab { text: card.strings.t("overview"); selected: !card.advanced; onClicked: card.widget.page = "overview" }
        Tab { text: card.strings.t("activity"); selected: card.advanced; onClicked: card.widget.page = "activity" }
      }
      Rule {}
      Label {
        width: parent.width
        visible: Pulse.Sampler.unavailable
        color: Pulse.Sampler.highColor
        font.pixelSize: Style.font.bodySmall
        text: card.strings.t("telemetryUnavailable")
      }
      Loader {
        width: parent.width
        active: card.open || card.visible
        sourceComponent: card.advanced ? processView : overviewView
      }
    }
  }

  property Component overviewView: Component {
    Column {
      spacing: Style.space(9)
      RowLayout {
        width: parent.width
        spacing: Style.space(14)
        Metric {
          caption: card.strings.t("cpu")
          series: "cpu"
          tint: Pulse.Sampler.cpuColor
          percent: card.sample.cpu
          livePercent: card.latest.cpu
          value: card.widget.pct(percent)
          note: card.primaryTempLabel + " · " + card.widget.degrees(card.sample.temp)
          noteTint: card.widget.thermalColor(card.heatLevel, card.ink)
        }
        Metric {
          caption: card.strings.t("ram")
          series: "ram"
          tint: Pulse.Sampler.ramColor
          percent: card.widget.ratio(card.ram[0], card.ram[1])
          livePercent: card.latest.memory ? card.widget.ratio(card.latest.memory[0], card.latest.memory[1]) : null
          value: card.widget.pct(percent)
          note: card.ram[1] ? card.strings.t("usedOf").arg(card.widget.bytes(card.ram[0])).arg(card.widget.bytes(card.ram[1])) : "—"
        }
      }
      RowLayout {
        width: parent.width
        spacing: Style.space(5)
        Muted {
          Layout.fillWidth: true
          text: card.review ? card.strings.t("secondsAgo").arg(Commons.I18n.formatNumber(card.reviewAge)) : card.strings.t("history")
        }
        Tab {
          text: card.strings.t("tenSeconds")
          enabled: card.availableSeconds >= 10
          onClicked: card.reviewAt(10)
        }
        Tab { text: card.strings.t("live"); selected: !card.review; onClicked: card.review = null }
      }
      Controls.Slider {
        id: timeline
        width: parent.width
        height: Style.space(14)
        from: -card.availableSeconds
        to: 0
        value: -card.reviewAge
        enabled: card.availableSeconds > 0
        stepSize: 2
        focusPolicy: Qt.StrongFocus
        Accessible.name: card.strings.t("history")
        onMoved: card.reviewAt(-value)
        background: Rectangle {
          x: timeline.leftPadding
          y: Math.round((timeline.height - height) / 2)
          width: timeline.availableWidth
          height: Style.space(2)
          radius: height / 2
          color: Commons.Util.alpha(card.ink, 0.33)
        }
        handle: Rectangle {
          x: timeline.leftPadding + timeline.visualPosition * (timeline.availableWidth - width)
          y: Math.round((timeline.height - height) / 2)
          width: Style.space(9)
          height: width
          radius: width / 2
          color: timeline.enabled ? card.accent : card.ink
          opacity: timeline.enabled ? 1 : 0.4
          border.width: timeline.activeFocus ? 1 : 0
          border.color: card.ink
        }
      }
      Rule {}
      Detail {
        caption: card.strings.t("network") + " · " + (card.sample.iface || card.strings.t("noRoute"))
        value: traffic.scaleMax > 0 ? card.strings.t("networkScale").arg(card.widget.bytes(traffic.scaleMax, true)) : "—"
      }
      Detail {
        caption: card.strings.t("download")
        value: card.widget.bytes(card.sample.net ? card.sample.net[0] : null, true)
        hot: Pulse.Sampler.downloadColor
      }
      Pulse.HistoryChart {
        id: traffic
        width: parent.width
        height: Style.space(75)
        guide: true
        series: "network"
        samples: card.open ? card.widget.history : null
        cursor: card.review
        ink: Pulse.Sampler.downloadColor
        secondary: Pulse.Sampler.uploadColor
      }
      Detail {
        caption: card.strings.t("upload")
        value: card.widget.bytes(card.sample.net ? card.sample.net[1] : null, true)
        hot: Pulse.Sampler.uploadColor
      }
      Rule {}
      Detail {
        caption: card.strings.t("disk")
        value: card.sample.disk ? card.strings.t("diskFree").arg(card.widget.bytes(card.sample.disk[1])) : "—"
      }
      Detail {
        caption: card.sample.io ? card.strings.t("diskRates").arg(card.widget.bytes(card.sample.io[0], true)).arg(card.widget.bytes(card.sample.io[1], true)) : card.strings.t("diskRates").arg("—").arg("—")
        value: card.sample.disk ? card.widget.pct(card.widget.ratio(card.sample.disk[0], card.sample.disk[0] + card.sample.disk[1])) : "—"
      }
      Detail {
        caption: card.widget.valid(card.sample.gpu) ? card.strings.t("gpu") : card.strings.t("gpuUnavailable")
        value: card.widget.pct(card.sample.gpu)
      }
      Detail {
        caption: card.ram[1] ? card.strings.t("swap").arg(card.widget.bytes(card.ram[2])).arg(card.widget.bytes(card.ram[3])) : card.strings.t("swap").arg("—").arg("—")
        value: card.widget.valid(card.sample.limit) ? card.strings.t("limit").arg(card.widget.degrees(card.sample.limit)) : "—"
      }
      Muted { width: parent.width; visible: card.secondaryTemperatureRows.length > 0; text: card.strings.t("temperatures") }
      Repeater {
        model: card.secondaryTemperatureRows
        RowLayout {
          required property var modelData
          width: parent.width
          spacing: Style.space(8)
          Muted { text: modelData.label; Layout.fillWidth: true }
          Label {
            text: card.widget.degrees(modelData.temp)
            color: card.widget.thermalColor(card.widget.thermalLevel(modelData.temp, modelData.limit), card.ink)
            font.bold: true
            font.pixelSize: Style.font.bodySmall
          }
        }
      }
      Label {
        width: parent.width
        visible: card.heatLevel === 3
        color: Pulse.Sampler.highColor
        font.bold: true
        text: card.strings.t(card.sample.temp >= card.sample.limit ? "thermalCritical" : "thermalWarm")
      }
      Rule {}
      RowLayout {
        width: parent.width
        spacing: Style.space(3)
        Muted { text: card.strings.t("barDisplay"); Layout.fillWidth: true }
        Repeater {
          model: ["Trace", "Meters", "Numbers", "Minimal"]
          Tab {
            required property string modelData
            text: card.strings.t(modelData.toLowerCase())
            selected: card.widget.displayMode === modelData
            onClicked: card.widget.chooseDisplay(modelData)
          }
        }
      }
    }
  }

  property Component processView: Component {
    Column {
      spacing: Style.space(9)
      Row {
        spacing: Style.space(3)
        Tab { text: card.strings.t("cpuSort"); selected: card.byCpu; onClicked: card.byCpu = true }
        Tab { text: card.strings.t("ramSort"); selected: !card.byCpu; onClicked: card.byCpu = false }
      }
      Rectangle {
        width: parent.width
        height: Style.space(27)
        radius: Style.space(4)
        color: Commons.Util.alpha(card.ink, 0.07)
        border.width: 1
        border.color: searchInput.activeFocus ? card.accent : Commons.Util.alpha(card.ink, 0.22)
        TextInput {
          id: searchInput
          anchors.fill: parent
          anchors.leftMargin: Style.space(7)
          anchors.rightMargin: Style.space(7)
          verticalAlignment: TextInput.AlignVCenter
          color: card.ink
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          selectByMouse: true
          text: card.processQuery
          Accessible.name: card.strings.t("filterProcess")
          onTextEdited: card.processQuery = text
        }
        Text {
          anchors.left: searchInput.left
          anchors.verticalCenter: parent.verticalCenter
          visible: !searchInput.text.length
          textFormat: Text.PlainText
          text: card.strings.t("filterProcess")
          color: card.ink
          opacity: 0.48
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
      RowLayout {
        width: parent.width
        spacing: Style.space(8)
        Muted { text: card.strings.t("process"); Layout.fillWidth: true }
        Muted { text: "PID"; Layout.preferredWidth: Style.space(55); horizontalAlignment: Text.AlignRight }
        Muted { text: card.strings.t("cpu"); Layout.preferredWidth: Style.space(58); horizontalAlignment: Text.AlignRight }
        Muted { text: card.strings.t("ram"); Layout.preferredWidth: Style.space(75); horizontalAlignment: Text.AlignRight }
      }
      Rule {}
      Muted {
        width: parent.width
        visible: !card.rows.length
        text: Pulse.Sampler.activityUnavailable
          ? card.strings.t("processUnavailable")
          : card.processQuery.length > 0
            ? card.strings.t("noProcessMatch")
            : card.byCpu ? card.strings.t(card.activity.ready ? "noCpu" : "waiting") : card.strings.t(card.activity.ram ? "noRam" : "sampling")
      }
      Repeater {
        model: card.rows
        Item {
          required property var modelData
          width: parent.width
          height: Math.max(Style.space(20), rowLayout.implicitHeight)
          Rectangle {
            anchors.fill: parent
            radius: Style.space(3)
            color: Commons.Util.alpha(card.accent, 0.13)
            visible: card.selectedProcess !== null && card.selectedProcess[0] === modelData[0]
          }
          RowLayout {
            id: rowLayout
            anchors.fill: parent
            spacing: Style.space(8)
            Label { text: modelData[1]; Layout.fillWidth: true }
            Muted { text: String(modelData[0]); Layout.preferredWidth: Style.space(55); horizontalAlignment: Text.AlignRight }
            Label { text: card.widget.pct(modelData[2], 1); Layout.preferredWidth: Style.space(58); horizontalAlignment: Text.AlignRight; font.bold: card.byCpu }
            Label { text: card.widget.bytes(modelData[3]); Layout.preferredWidth: Style.space(75); horizontalAlignment: Text.AlignRight; font.bold: !card.byCpu }
          }
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.selectedProcess = modelData
          }
        }
      }
      Muted {
        width: parent.width
        visible: card.selectedDetails !== null
        text: card.selectedDetails
          ? card.strings.t("processDetails")
              .arg(String(card.selectedDetails[0]))
              .arg(String(card.selectedDetails[4] || 0))
              .arg(card.widget.pct(card.selectedDetails[2], 1))
              .arg(card.widget.bytes(card.selectedDetails[3]))
          : ""
      }
      Rule {}
      Muted {
        width: parent.width
        wrapMode: Text.WordWrap
        text: card.strings.t("cpuBasis")
      }
    }
  }
}
