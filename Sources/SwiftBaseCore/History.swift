import Foundation

/// Each ID's recent (time, value) points, for timeseries, split into segments
/// wherever the ID was missing from a frame. Ported from
/// tributaries-base-components' `gui/timeseries.py`.
public struct History: Sendable {
    public typealias Point = (t: Double, v: Double)
    private var segmentsByID: [String: [[Point]]] = [:]
    private var open: Set<String> = []

    public init() {}

    public mutating func add(_ now: Double, _ values: [String: Double]) {
        for (id, value) in values {
            var segments = segmentsByID[id] ?? []
            if !open.contains(id) || segments.isEmpty { segments.append([]) }
            segments[segments.count - 1].append((now, value))
            segmentsByID[id] = segments
        }
        open = Set(values.keys)
    }

    /// Drops points older than `keepSeconds`, keeping one before the cutoff so the
    /// line runs to the left edge. Forgets an ID once its line has scrolled off.
    public mutating func prune(now: Double, keepSeconds: Double) {
        let cutoff = now - keepSeconds
        for id in Array(segmentsByID.keys) {
            var kept: [[Point]] = []
            for var segment in segmentsByID[id] ?? [] {
                var drop = 0
                while segment.count - drop > 1, segment[drop + 1].t < cutoff { drop += 1 }
                if drop > 0 { segment.removeFirst(drop) }
                if !segment.isEmpty, segment.count > 1 || segment[0].t >= cutoff { kept.append(segment) }
            }
            if kept.isEmpty {
                segmentsByID[id] = nil
                open.remove(id)
            } else {
                segmentsByID[id] = kept
            }
        }
    }

    public func segments(_ id: String) -> [[Point]] { segmentsByID[id] ?? [] }

    public var ids: [String] { segmentsByID.keys.sorted() }

    /// Whether the ID was in the latest frame.
    public func isOpen(_ id: String) -> Bool { open.contains(id) }

    public var valueRange: (lo: Double, hi: Double)? {
        var lo = Double.infinity
        var hi = -Double.infinity
        for segments in segmentsByID.values {
            for segment in segments {
                for p in segment {
                    lo = min(lo, p.v)
                    hi = max(hi, p.v)
                }
            }
        }
        return lo <= hi ? (lo, hi) : nil
    }

    public mutating func clear() {
        segmentsByID.removeAll()
        open.removeAll()
    }
}

/// Time constant for a fitted axis to shrink back once large values scroll off.
/// It grows at once.
public let axisShrinkSeconds = 3.0

/// A y range that fits the data: it grows at once to take in new values and
/// shrinks back slowly, so the lines don't jump about.
public struct AxisFit: Sendable, Equatable {
    public private(set) var lo: Double?
    public private(set) var hi: Double?

    public init() {}

    @discardableResult
    public mutating func update(_ data: (lo: Double, hi: Double), dt: Double) -> (lo: Double, hi: Double) {
        guard let oldLo = lo, let oldHi = hi else {
            (lo, hi) = (data.lo, data.hi)
            return data
        }
        let k = 1 - exp(-max(0, dt) / axisShrinkSeconds)
        let newLo = data.lo < oldLo ? data.lo : oldLo + (data.lo - oldLo) * k
        let newHi = data.hi > oldHi ? data.hi : oldHi + (data.hi - oldHi) * k
        (lo, hi) = (newLo, newHi)
        return (newLo, newHi)
    }

    public mutating func clear() {
        lo = nil
        hi = nil
    }
}

/// The axis to draw: the configured ends, the fitted ones padded by 5% where not
/// configured, and never empty.
public func yRange(fitLo: Double, fitHi: Double, yMin: Double?, yMax: Double?) -> (lo: Double, hi: Double) {
    let pad = 0.05 * (fitHi - fitLo)
    let lo = yMin ?? fitLo - pad
    let hi = yMax ?? fitHi + pad
    if hi > lo { return (lo, hi) }
    // Flat data, or data entirely beyond a configured end. (Configure refuses
    // y_min >= y_max, so both ends can't be configured here.)
    if yMin != nil { return (lo, lo + max(abs(lo), 1)) }
    if yMax != nil { return (hi - max(abs(hi), 1), hi) }
    let half = 0.5 * max(abs(lo), 1)
    return (lo - half, lo + half)
}

/// Round-numbered ticks between lo and hi, about `count` of them.
public func niceTicks(_ lo: Double, _ hi: Double, count: Int = 5) -> [Double] {
    guard hi > lo else { return [lo] }
    let raw = (hi - lo) / Double(max(1, count))
    let magnitude = pow(10, floor(log10(raw)))
    let step = [1.0, 2, 5, 10].map { $0 * magnitude }.first { $0 >= raw } ?? 10 * magnitude
    let first = ceil(lo / step) * step
    let n = Int((hi - first) / step + 1e-9)
    return (0...max(0, n)).map { first + Double($0) * step }
}

/// (y, x, text) labels moved apart vertically so none are closer than `gap`,
/// keeping their order and staying centered on where they were.
public func spread(_ labels: [(y: Double, x: Double, text: String)], gap: Double) -> [(y: Double, x: Double, text: String)] {
    let ordered = labels.sorted { ($0.y, $0.x, $0.text) < ($1.y, $1.x, $1.text) }
    var placed: [(y: Double, x: Double, text: String)] = []
    for label in ordered {
        var y = label.y
        if let last = placed.last, y < last.y + gap { y = last.y + gap }
        placed.append((y, label.x, label.text))
    }
    guard !placed.isEmpty else { return [] }
    // Shift the stack back up by the average distance its labels were pushed down.
    let drift = (placed.map(\.y).reduce(0, +) - ordered.map(\.y).reduce(0, +)) / Double(placed.count)
    return placed.map { ($0.y - drift, $0.x, $0.text) }
}

/// A tick's label: plain, or in scientific notation when very large or small.
public func tickLabel(_ v: Double) -> String {
    if v != 0, abs(v) >= 1e5 || abs(v) < 1e-3 { return String(format: "%.2g", v) }
    return String(format: "%.6g", v)
}
