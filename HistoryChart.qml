import QtQuick
import qs.Commons
import qs.Commons as Commons
import "." as Pulse

Canvas {
  id: chart
  property var samples
  property string series: "cpu"
  property int windowSize: 90
  property bool guide: false
  property var cursor: null
  property color ink: Commons.Color.accent
  property color secondary: Commons.Color.popups.text
  readonly property bool traffic: series === "network"
  property real scaleMax: 0
  Accessible.name: traffic ? "Network traffic history" : series === "ram" ? "RAM usage history" : "CPU usage history"

  onSamplesChanged: requestPaint()
  onCursorChanged: requestPaint()
  onGuideChanged: requestPaint()
  onInkChanged: requestPaint()
  onSecondaryChanged: requestPaint()
  onWidthChanged: requestPaint()
  onHeightChanged: requestPaint()

  Connections {
    target: chart.samples === Pulse.Sampler.history ? Pulse.Sampler : null
    function onHistoryChanged() { chart.requestPaint() }
  }

  function plotX(point, latest) {
    return 2 + (1 - (latest.stamp - point.stamp) / ((windowSize - 1) * 2)) * (width - 4)
  }

  function paintLine(ctx, latest, baseline) {
    ctx.beginPath()
    ctx.strokeStyle = ink
    ctx.lineWidth = Style.spaceReal(guide ? 1.85 : 1.55)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    let connected = false
    let endpoint = null
    for (let i = Math.max(0, samples.length - windowSize); i < samples.length; i++) {
      const point = samples[i]
      const value = !point ? null : series === "ram"
        ? (point.memory && point.memory[1] > 0 ? point.memory[0] / point.memory[1] * 100 : null) : point.cpu
      if (!Number.isFinite(value)) { connected = false; continue }
      const x = plotX(point, latest)
      if (x < 0) { connected = false; continue }
      const y = baseline - 1 - Math.max(0, Math.min(1, value / 100)) * (baseline - 3)
      if (point === latest) endpoint = y
      if (connected) ctx.lineTo(x, y)
      else { ctx.moveTo(x, y); ctx.lineTo(x + 0.5, y) }
      connected = true
    }
    ctx.stroke()
    if (endpoint !== null) {
      ctx.beginPath()
      ctx.fillStyle = ink
      ctx.arc(width - 2, endpoint, guide ? 1.8 : 1.35, 0, Math.PI * 2)
      ctx.fill()
    }
  }

  function paintTraffic(ctx, latest, baseline) {
    const first = Math.max(0, samples.length - windowSize)
    let peak = 0
    for (let i = first; i < samples.length; i++) {
      const point = samples[i]
      if (point && point.net && plotX(point, latest) >= 0)
        peak = Math.max(peak, point.net[0], point.net[1])
    }
    scaleMax = peak ? Math.max(1024, Math.pow(2, Math.ceil(Math.log2(peak)))) : 0
    if (!scaleMax) return
    const barWidth = Math.max(0.8, (width - 4) / windowSize * 0.78)
    const amplitude = baseline - 1
    for (let i = first; i < samples.length; i++) {
      const point = samples[i]
      if (!point || !point.net) continue
      const x = plotX(point, latest)
      if (x < 0) continue
      const down = point.net[0] / scaleMax * amplitude
      const up = point.net[1] / scaleMax * amplitude
      if (down > 0) {
        ctx.fillStyle = ink
        ctx.fillRect(x - barWidth, baseline - down, barWidth, down)
      }
      if (up > 0) {
        ctx.fillStyle = secondary
        ctx.fillRect(x - barWidth, baseline + 1, barWidth, up)
      }
    }
  }

  onPaint: {
    const ctx = getContext("2d")
    ctx.clearRect(0, 0, width, height)
    const baseline = traffic ? Math.floor(height / 2) : height - 1
    if (guide) {
      ctx.fillStyle = Commons.Util.alpha(Commons.Color.popups.text, 0.12)
      if (traffic) {
        ctx.fillRect(0, Math.round(height / 4), width, 1)
        ctx.fillRect(0, Math.round(3 * height / 4), width, 1)
      } else {
        ctx.fillRect(0, Math.round(height / 2), width, 1)
      }
    }
    ctx.fillStyle = Commons.Util.alpha(Commons.Color.popups.text, traffic ? 0.38 : 0.22)
    ctx.fillRect(0, baseline, width, 1)
    if (width < 5 || height < 5 || !samples || !samples.length) { scaleMax = 0; return }
    const latest = samples[samples.length - 1]
    if (traffic) paintTraffic(ctx, latest, baseline)
    else paintLine(ctx, latest, baseline)
    if (cursor) {
      const x = plotX(cursor, latest)
      ctx.fillStyle = Commons.Util.alpha(Commons.Color.popups.text, 0.8)
      ctx.fillRect(x, 0, 1, height)
    }
  }
}
