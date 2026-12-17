import CoreGraphics
import Synchronization
import SwiftBaseCore
import TributariesKit
import TributariesUI

let dotsSchema: JSONValue = [
    "type": "object",
    "additionalProperties": false,
    "properties": [
        "rate_hz": [
            "type": "number", "exclusiveMinimum": 0, "maximum": 1000, "default": 30,
            "description": "Frames per second.",
        ],
        "radius_px": [
            "type": "number", "minimum": 2, "maximum": 100, "default": 10,
            "description": "How big the dots are drawn, in pixels. Clicking within this distance grabs one.",
        ],
    ],
]

func makeDotsSpec(surfaces: any SurfaceHost) -> FactorySpec {
    FactorySpec(
        name: "dots",
        description: "Dots you add, drag, and delete with the mouse or a finger, drawn over whatever is "
            + "showing. Emits (x, y) per dot in the unit square, origin at the top left.",
        input: nil,
        output: PortSpec(.single, 2),
        configSchema: dotsSchema,
        makeModel: { id in await DotsSource.make(id: id, surfaces: surfaces) }
    )
}

/// The dots source. The view is the only way to change the dots; Reset deletes
/// them all. It emits every dot's position each step, whether or not the view is
/// showing, in its own unit square: the view's pan, zoom, and rotation are for
/// display only.
final class DotsSource: Model {
    let id: String
    private struct State {
        var model = DotsModel()
        var radius = 10.0
        var transform = ViewTransform.identity
    }

    private let state = Mutex(State())
    private let surfaces: (any SurfaceHost)?

    @MainActor
    static func make(id: String, surfaces: any SurfaceHost) -> DotsSource {
        let source = DotsSource(id: id, surfaces: surfaces)
        surfaces.show(Surface(id: id, role: .overlay, preferredSize: CGSize(width: 600, height: 600)) {
            DotsView(source: source)
        })
        return source
    }

    init(id: String, surfaces: (any SurfaceHost)? = nil) {
        self.id = id
        self.surfaces = surfaces
    }

    func configure(_ config: [String: JSONValue]) throws {
        let radius = config["radius_px"]?.doubleValue ?? 10
        state.withLock { $0.radius = radius }
    }

    func reset() {
        state.withLock { $0.model.clear() }
    }

    func runStateChanged(_ state: RunState) {}

    func advance(now: Double, inputs: [Snapshot?]) -> [EntryKey: [Double]]? {
        state.withLock { s in
            Dictionary(uniqueKeysWithValues: s.model.positions.map { (EntryKey.single($0.id), [$0.x, $0.y]) })
        }
    }

    func exit() async {
        if let surfaces {
            await MainActor.run { [id] in surfaces.remove(id: id) }
        }
    }

    // MARK: For the view

    var model: DotsModel { state.withLock { $0.model } }
    var radius: Double { state.withLock { $0.radius } }

    var transform: ViewTransform {
        get { state.withLock { $0.transform } }
        set { state.withLock { $0.transform = newValue } }
    }

    func edit<R>(_ body: (inout DotsModel) -> R) -> R {
        state.withLock { body(&$0.model) }
    }
}
