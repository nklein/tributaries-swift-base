import Charts
import CoreGraphics
import SwiftBaseCore
import SwiftUI
import Synchronization
import TributariesKit
import TributariesUI

let pieSchema: JSONValue = [
    "type": "object",
    "additionalProperties": false,
    "properties": [
        "smooth_s": [
            "type": "number", "minimum": 0, "maximum": 10, "default": 0.3,
            "description": "Time constant, in seconds, for slices easing to new sizes. 0 to jump.",
        ],
        "labels": [
            "type": "boolean", "default": true,
            "description": "Show each slice's ID and percentage.",
        ],
        "total": [
            "type": "boolean", "default": true,
            "description": "Show the total of every value.",
        ],
    ],
]

func makePieSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "pie/single/1",
        description: "Shows the latest number per ID as a pie chart, one slice per ID in the ID's color. "
            + "Negative values count as 0.",
        input: PortSpec(.single, 1),
        configSchema: pieSchema,
        make: { id in await PieSink.make(id: id, surfaces: surfaces) }
    )
}

/// Keeps each ID's share. Slices are in ID order, so they don't change places as
/// values change, and they ease toward their new sizes. While paused, no frames
/// arrive, so the pie holds still.
final class PieSink: Sink {
    let id: String
    struct Look: Sendable, Equatable {
        var smoothSeconds = 0.3
        var labels = true
        var total = true
    }

    private struct State {
        var slices = Slices()
        var started = false
        var lastTick: Double?
        var look = Look()
    }

    private let state = Mutex(State())
    private let surfaces: (any SurfaceHost)?

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> PieSink {
        let sink = PieSink(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, preferredSize: CGSize(width: 480, height: 480)) { PieView(sink: sink) })
        return sink
    }

    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
    }

    func configure(_ config: [String: JSONValue]) throws {
        let look = Look(
            smoothSeconds: config["smooth_s"]?.doubleValue ?? 0.3,
            labels: config["labels"]?.boolValue ?? true,
            total: config["total"]?.boolValue ?? true
        )
        state.withLock { $0.look = look }
    }

    func reset() {
        state.withLock { s in
            s.slices.clear()
            s.started = false
        }
    }

    func receive(_ snapshot: Snapshot) {
        let values = singleValues(snapshot)
        state.withLock { s in
            s.started = true
            s.slices.set(values)
        }
    }

    func runStateChanged(_ state: RunState) {}

    func exit() async {
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }

    struct Slice: Identifiable {
        var id: String
        var extent: Double
    }

    /// What one frame draws, with the slices eased to now. Nil before the first frame.
    func picture(now: Double) -> (slices: [Slice], total: Double, look: Look)? {
        state.withLock { s in
            let dt = s.lastTick.map { now - $0 } ?? 0
            s.lastTick = now
            s.slices.ease(dt: dt, smoothSeconds: s.look.smoothSeconds)
            guard s.started else { return nil }
            return (s.slices.angles.map { Slice(id: $0.id, extent: $0.extent) }, s.slices.total, s.look)
        }
    }
}

struct PieView: View {
    let sink: PieSink

    var body: some View {
        TimelineView(.animation) { timeline in
            content(sink.picture(now: monotonicNow()), date: timeline.date)
        }
        .padding(28)
        .background(.black)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func content(_ picture: (slices: [PieSink.Slice], total: Double, look: PieSink.Look)?, date: Date) -> some View {
        if let picture, !picture.slices.isEmpty {
            Chart(picture.slices) { slice in
                SectorMark(angle: .value("share", slice.extent), angularInset: picture.slices.count > 1 ? 0.5 : 0)
                    .foregroundStyle(IDColor.color(for: slice.id))
                    .annotation(position: .overlay) {
                        // Too thin to label below 12°.
                        if picture.look.labels, slice.extent >= 12 {
                            Text("\(slice.id)\n\(Int((slice.extent / 3.6).rounded()))%")
                                .font(.system(size: 11))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color(white: 0.07))
                        }
                    }
            }
            .chartLegend(.hidden)
            .overlay(alignment: .topLeading) {
                if picture.look.total {
                    Text("total \(String(format: "%.6g", picture.total))")
                        .font(.system(size: 11)).foregroundStyle(hintColor)
                        .offset(x: -20, y: -20)
                }
            }
        } else {
            Text(picture == nil ? "waiting for frames" : "nothing to show")
                .font(.system(size: 12)).foregroundStyle(hintColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
