/// Each ID's recent positions, for plot's trails. An ID that leaves a frame loses
/// its trail. Ported from tributaries-base-components' `gui/plot.py`.
public struct Trails: Sendable {
    private var points: [String: [(t: Double, x: Double, y: Double)]] = [:]

    public init() {}

    public mutating func add(_ now: Double, _ positions: [String: (x: Double, y: Double)]) {
        for gone in points.keys where positions[gone] == nil { points[gone] = nil }
        for (id, p) in positions { points[id, default: []].append((now, p.x, p.y)) }
    }

    /// Drops points older than `keepSeconds`, always keeping each ID's latest.
    public mutating func prune(now: Double, keepSeconds: Double) {
        for id in points.keys {
            guard let trail = points[id], trail.count > 1 else { continue }
            let firstKept = trail.firstIndex { $0.t >= now - keepSeconds } ?? trail.count - 1
            if firstKept > 0 { points[id] = Array(trail[min(firstKept, trail.count - 1)...]) }
        }
    }

    public func path(_ id: String) -> [(x: Double, y: Double)] {
        (points[id] ?? []).map { ($0.x, $0.y) }
    }

    /// The path with each point's time, oldest first.
    public func timedPath(_ id: String) -> [(t: Double, x: Double, y: Double)] {
        points[id] ?? []
    }

    /// How bright a trail is at its oldest end, `trailSeconds` ago, relative to its dot.
    public static let endBrightness = 0.1

    /// How bright a trail is `age` seconds back: 1 at the dot, fading linearly to
    /// `endBrightness` at `trailSeconds` ago.
    public static func brightness(age: Double, trailSeconds: Double) -> Double {
        guard trailSeconds > 0 else { return 1 }
        return 1 - (1 - endBrightness) * min(max(age / trailSeconds, 0), 1)
    }

    public mutating func clear() {
        points.removeAll()
    }
}
