import CoreGraphics
import SwiftBaseCore
import SwiftUI
import Synchronization
import TributariesKit
import TributariesUI

let plotSchema: JSONValue = [
    "type": "object",
    "additionalProperties": false,
    "properties": [
        "radius_px": [
            "type": "number", "minimum": 1, "maximum": 100, "default": 6,
            "description": "How big the dots are drawn, in pixels.",
        ],
        "trail_s": [
            "type": "number", "minimum": 0, "maximum": 60, "default": 0,
            "description": "Seconds of each dot's recent path to draw behind it. 0 for none.",
        ],
        "labels": [
            "type": "boolean", "default": true,
            "description": "Show each dot's ID under it.",
        ],
    ],
]

func makePlotSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "plot",
        description: "Plots (x, y) per ID as dots, such as random-walk's or dots' output. The unit "
            + "square's origin is at the top left, and the view's longer side spans 0 to 1.",
        input: PortSpec(.single, 2),
        configSchema: plotSchema,
        make: { id in await PlotSink.make(id: id, surfaces: surfaces) }
    )
}

/// Keeps the latest positions, and trails of recent ones. While paused, no
/// frames arrive, so the plot holds still.
final class PlotSink: Sink {
    let id: String
    struct Look: Sendable, Equatable {
        var radius = 6.0
        var trailSeconds = 0.0
        var labels = true
    }

    private struct State {
        /// Nil until the first frame.
        var positions: [String: (x: Double, y: Double)]?
        var trails = Trails()
        var look = Look()
    }

    private let state = Mutex(State())
    private let surfaces: (any SurfaceHost)?

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> PlotSink {
        let sink = PlotSink(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, preferredSize: CGSize(width: 600, height: 600)) { PlotView(sink: sink) })
        return sink
    }

    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
    }

    func configure(_ config: [String: JSONValue]) throws {
        let look = Look(
            radius: config["radius_px"]?.doubleValue ?? 6,
            trailSeconds: config["trail_s"]?.doubleValue ?? 0,
            labels: config["labels"]?.boolValue ?? true
        )
        state.withLock { $0.look = look }
    }

    func reset() {
        state.withLock { $0.trails.clear() }
    }

    func receive(_ snapshot: Snapshot) {
        let now = monotonicNow()
        let p = positions(snapshot)
        state.withLock { s in
            s.positions = p
            s.trails.add(now, p)
            s.trails.prune(now: now, keepSeconds: s.look.trailSeconds)
        }
    }

    func runStateChanged(_ state: RunState) {}

    func exit() async {
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }

    /// What one frame draws, with trails pruned to now.
    func picture(now: Double) -> (positions: [String: (x: Double, y: Double)]?, trails: [String: [(x: Double, y: Double)]], look: Look) {
        state.withLock { s in
            s.trails.prune(now: now, keepSeconds: s.look.trailSeconds)
            var trails: [String: [(x: Double, y: Double)]] = [:]
            if s.look.trailSeconds > 0, let positions = s.positions {
                for id in positions.keys { trails[id] = s.trails.path(id) }
            }
            return (s.positions, trails, s.look)
        }
    }
}

struct PlotView: View {
    let sink: PlotSink

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                _ = timeline.date  // redraw every frame
                draw(in: &context, size: size)
            }
        }
        .background(.black)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let (positions, trails, look) = sink.picture(now: monotonicNow())
        guard let positions else {
            drawHint("waiting for frames", in: &context, size: size)
            return
        }
        let square = UnitSquare(size: size)
        for (id, path) in trails where path.count > 1 {
            var line = Path()
            line.addLines(path.map { square.toView(CGPoint(x: $0.x, y: $0.y)) })
            context.stroke(line, with: .color(IDColor.color(for: id)), lineWidth: 2)
        }
        let r = look.radius
        for id in positions.keys.sorted() {
            let p = square.toView(CGPoint(x: positions[id]!.x, y: positions[id]!.y))
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(IDColor.color(for: id)))
            if look.labels {
                context.draw(
                    Text(id).font(.system(size: 10)).foregroundStyle(hintColor),
                    at: CGPoint(x: p.x, y: p.y + r + 2), anchor: .top
                )
            }
        }
    }
}
