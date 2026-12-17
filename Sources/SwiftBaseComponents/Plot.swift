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
            "type": "number", "minimum": 0, "maximum": 60, "default": 3,
            "description": "Seconds of each dot's recent path to draw behind it, fading as it goes back. 0 for none.",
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
        var trailSeconds = 3.0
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
            trailSeconds: config["trail_s"]?.doubleValue ?? 3,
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
    func picture(now: Double) -> (positions: [String: (x: Double, y: Double)]?, trails: [String: [(t: Double, x: Double, y: Double)]], look: Look) {
        state.withLock { s in
            s.trails.prune(now: now, keepSeconds: s.look.trailSeconds)
            var trails: [String: [(t: Double, x: Double, y: Double)]] = [:]
            if s.look.trailSeconds > 0, let positions = s.positions {
                for id in positions.keys { trails[id] = s.trails.timedPath(id) }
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
        let now = monotonicNow()
        let (positions, trails, look) = sink.picture(now: now)
        guard let positions else {
            drawHint("waiting for frames", in: &context, size: size)
            return
        }
        let square = UnitSquare(size: size)
        for (id, path) in trails where path.count > 1 {
            let color = IDColor.color(for: id)
            // One line per step, each as bright as its middle's age. On the black
            // background, opacity is brightness.
            for (a, b) in zip(path, path.dropFirst()) {
                var line = Path()
                line.addLines([square.toView(CGPoint(x: a.x, y: a.y)), square.toView(CGPoint(x: b.x, y: b.y))])
                let brightness = Trails.brightness(age: now - (a.t + b.t) / 2, trailSeconds: look.trailSeconds)
                context.stroke(line, with: .color(color.opacity(brightness)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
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
