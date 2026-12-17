import Charts
import CoreGraphics
import SwiftBaseCore
import SwiftUI
import Synchronization
import TributariesKit
import TributariesUI

let timeseriesSchema: JSONValue = [
    "type": "object",
    "additionalProperties": false,
    "properties": [
        "window_s": [
            "type": "number", "minimum": 1, "maximum": 3600, "default": 60,
            "description": "How many seconds of history the graph shows.",
        ],
        "y_min": [
            "type": ["number", "null"], "default": nil,
            "description": "The bottom of the y axis. Null to fit the data.",
        ],
        "y_max": [
            "type": ["number", "null"], "default": nil,
            "description": "The top of the y axis. Null to fit the data.",
        ],
        "line_px": [
            "type": "number", "minimum": 1, "maximum": 20, "default": 2,
            "description": "Line width, in pixels.",
        ],
        "labels": [
            "type": "boolean", "default": true,
            "description": "Show each ID at the right end of its line.",
        ],
    ],
]

func makeTimeseriesSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "timeseries/single/1",
        description: "Graphs one number per ID over time, as a line in the ID's color, scrolling over "
            + "the last `window_s` seconds.",
        input: PortSpec(.single, 1),
        configSchema: timeseriesSchema,
        make: { id in await TimeseriesSink.make(id: id, surfaces: surfaces) }
    )
}

/// Keeps each ID's recent values. Points are placed at the time each frame
/// arrived, and the graph scrolls so the right edge is now. An ID that leaves the
/// frame ends its line; if it comes back, a new line starts. While paused, no
/// frames arrive, so the lines stop and scroll off to the left.
final class TimeseriesSink: Sink {
    let id: String
    struct Look: Sendable, Equatable {
        var windowSeconds = 60.0
        var yMin: Double?
        var yMax: Double?
        var lineWidth = 2.0
        var labels = true
    }

    private struct State {
        var history = History()
        var fit = AxisFit()
        var started = false
        var lastTick: Double?
        var look = Look()
    }

    private let state = Mutex(State())
    private let surfaces: (any SurfaceHost)?

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> TimeseriesSink {
        let sink = TimeseriesSink(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, preferredSize: CGSize(width: 720, height: 360)) { TimeseriesView(sink: sink) })
        return sink
    }

    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
    }

    func configure(_ config: [String: JSONValue]) throws {
        let look = Look(
            windowSeconds: config["window_s"]?.doubleValue ?? 60,
            yMin: config["y_min"]?.doubleValue,
            yMax: config["y_max"]?.doubleValue,
            lineWidth: config["line_px"]?.doubleValue ?? 2,
            labels: config["labels"]?.boolValue ?? true
        )
        if let lo = look.yMin, let hi = look.yMax, lo >= hi {
            throw ConfigError("y_min must be less than y_max")
        }
        state.withLock { $0.look = look }
    }

    func reset() {
        state.withLock { s in
            s.history.clear()
            s.fit.clear()
            s.started = false
        }
    }

    func receive(_ snapshot: Snapshot) {
        let now = monotonicNow()
        let values = singleValues(snapshot)
        state.withLock { s in
            s.started = true
            s.history.add(now, values)
            s.history.prune(now: now, keepSeconds: s.look.windowSeconds)
        }
    }

    func runStateChanged(_ state: RunState) {}

    func exit() async {
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }

    /// One drawn line: a segment of one ID's history.
    struct Line: Identifiable {
        var id: String { "\(entity)#\(index)" }
        var entity: String
        var index: Int
        /// Seconds before now, and value.
        var points: [(age: Double, value: Double)]
    }

    struct Picture {
        /// Nil before the first frame.
        var lines: [Line]?
        /// Nil when there's nothing to show.
        var range: (lo: Double, hi: Double)?
        /// The IDs in the latest frame, to label at the ends of their lines.
        var open: Set<String>
        var look: Look
    }

    /// What one frame draws, with the history pruned and the axis fitted to now.
    func picture(now: Double) -> Picture {
        state.withLock { s in
            s.history.prune(now: now, keepSeconds: s.look.windowSeconds)
            let dt = s.lastTick.map { now - $0 } ?? 0
            s.lastTick = now
            if let data = s.history.valueRange { s.fit.update(data, dt: dt) }
            guard s.started else { return Picture(lines: nil, range: nil, open: [], look: s.look) }
            var lines: [Line] = []
            var open: Set<String> = []
            for entity in s.history.ids {
                for (index, segment) in s.history.segments(entity).enumerated() {
                    let points = segment.map { (age: min(now - $0.t, s.look.windowSeconds), value: $0.v) }
                    lines.append(Line(entity: entity, index: index, points: points))
                }
                if s.history.isOpen(entity) { open.insert(entity) }
            }
            let range = s.fit.lo.flatMap { lo in s.fit.hi.map { hi in yRange(fitLo: lo, fitHi: hi, yMin: s.look.yMin, yMax: s.look.yMax) } }
            return Picture(lines: lines, range: range, open: open, look: s.look)
        }
    }
}

struct TimeseriesView: View {
    let sink: TimeseriesSink

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { _ in
            content(sink.picture(now: monotonicNow()))
        }
        .padding(EdgeInsets(top: 12, leading: 8, bottom: 8, trailing: 8))
        .background(.black)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func content(_ picture: TimeseriesSink.Picture) -> some View {
        if let lines = picture.lines, let range = picture.range {
            chart(lines, range: range, picture: picture)
        } else {
            Text(picture.lines == nil ? "waiting for frames" : "nothing to show")
                .font(.system(size: 12)).foregroundStyle(hintColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func chart(_ lines: [TimeseriesSink.Line], range: (lo: Double, hi: Double), picture: TimeseriesSink.Picture) -> some View {
        let window = picture.look.windowSeconds
        return Chart {
            ForEach(lines) { line in
                let color = IDColor.color(for: line.entity)
                if line.points.count == 1, let p = line.points.first {
                    PointMark(x: .value("seconds ago", -p.age), y: .value("value", p.value))
                        .foregroundStyle(color)
                        .symbolSize(4 * picture.look.lineWidth * picture.look.lineWidth)
                } else {
                    ForEach(Array(line.points.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("seconds ago", -p.age), y: .value("value", p.value), series: .value("line", line.id))
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: picture.look.lineWidth))
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: -window...0)
        .chartYScale(domain: range.lo...range.hi)
        .chartXAxis {
            AxisMarks(values: [-window]) { _ in
                AxisTick()
                AxisValueLabel("−\(tickLabel(window)) s", anchor: .topLeading)
            }
            AxisMarks(values: [0.0]) { _ in
                AxisTick()
                AxisValueLabel("now", anchor: .topTrailing)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: niceTicks(range.lo, range.hi)) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Double.self) { Text(tickLabel(v)) } }
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            if picture.look.labels {
                GeometryReader { geometry in
                    labels(lines, open: picture.open, proxy: proxy, frame: proxy.plotFrame.map { geometry[$0] } ?? .zero)
                }
            }
        }
        .padding(.trailing, picture.look.labels ? 40 : 0)
    }

    /// Each open line's ID at its right end, spread apart so none overlap.
    private func labels(_ lines: [TimeseriesSink.Line], open: Set<String>, proxy: ChartProxy, frame: CGRect) -> some View {
        var ends: [(y: Double, x: Double, text: String)] = []
        for entity in open.sorted() {
            guard let last = lines.last(where: { $0.entity == entity })?.points.last,
                  let p = proxy.position(for: (x: -last.age, y: last.value))
            else { continue }
            ends.append((Double(p.y + frame.minY), Double(p.x + frame.minX), entity))
        }
        return ZStack(alignment: .topLeading) {
            ForEach(spread(ends, gap: 14), id: \.text) { label in
                Text(label.text)
                    .font(.system(size: 10))
                    .foregroundStyle(IDColor.color(for: label.text))
                    .fixedSize()
                    .position(x: label.x + 6 + 12, y: label.y)
            }
        }
    }
}
