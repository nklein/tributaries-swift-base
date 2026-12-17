import Foundation

/// A slice that has eased below this share, with its ID gone, is removed.
public let goneShare = 1e-3

/// Each ID's displayed share of the pie, easing toward its share of the latest
/// frame. Negative values count as 0. Ported from tributaries-base-components'
/// `gui/pie.py`.
public struct Slices: Sendable, Equatable {
    public private(set) var shown: [String: Double] = [:]
    public private(set) var target: [String: Double] = [:]
    /// The sum of the latest frame's values, negatives as 0.
    public private(set) var total = 0.0

    public init() {}

    public mutating func set(_ values: [String: Double]) {
        let clipped = values.mapValues { max(0, $0) }
        total = clipped.values.reduce(0, +)
        target = total > 0 ? clipped.mapValues { $0 / total } : [:]
        for id in target.keys where shown[id] == nil { shown[id] = 0 }
    }

    public mutating func ease(dt: Double, smoothSeconds: Double) {
        let k = smoothSeconds <= 0 ? 1 : 1 - exp(-max(0, dt) / smoothSeconds)
        for id in Array(shown.keys) {
            let goal = target[id] ?? 0
            shown[id, default: 0] += (goal - shown[id, default: 0]) * k
            if target[id] == nil, shown[id, default: 0] < goneShare { shown[id] = nil }
        }
    }

    /// (id, start, extent) per slice in degrees, clockwise from 12 o'clock, in ID
    /// order. Extents add up to 360 when anything is shown.
    public var angles: [(id: String, start: Double, extent: Double)] {
        let sum = shown.values.reduce(0, +)
        guard sum > 0 else { return [] }
        var start = 0.0
        return shown.keys.sorted().map { id in
            let extent = 360 * shown[id, default: 0] / sum
            defer { start += extent }
            return (id, start, extent)
        }
    }

    public mutating func clear() {
        shown.removeAll()
        target.removeAll()
        total = 0
    }
}
