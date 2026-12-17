/// The dots, by ID ("d1", "d2", ...), in the unit square. IDs are never reused,
/// even after a clear, so a new dot is always a new entity. Ported from
/// tributaries-base-components' `gui/dots.py`.
public struct DotsModel: Sendable, Equatable {
    /// Oldest first, so the newest is drawn on top.
    private var dots: [(id: String, x: Double, y: Double)] = []
    private var next = 1

    public init() {}

    public static func == (a: DotsModel, b: DotsModel) -> Bool {
        a.next == b.next && a.dots.elementsEqual(b.dots) { $0.id == $1.id && $0.x == $1.x && $0.y == $1.y }
    }

    /// Adds a dot, returning its new ID.
    @discardableResult
    public mutating func add(_ x: Double, _ y: Double) -> String {
        let id = "d\(next)"
        next += 1
        dots.append((id, x, y))
        return id
    }

    /// Moves a dot; an unknown ID is ignored.
    public mutating func move(_ id: String, _ x: Double, _ y: Double) {
        if let i = dots.firstIndex(where: { $0.id == id }) { dots[i] = (id, x, y) }
    }

    /// Removes a dot; an unknown ID is ignored.
    public mutating func remove(_ id: String) {
        dots.removeAll { $0.id == id }
    }

    public mutating func clear() {
        dots.removeAll()
    }

    /// Every dot, oldest first.
    public var positions: [(id: String, x: Double, y: Double)] { dots }

    public var isEmpty: Bool { dots.isEmpty }

    /// The dot within `radius` of (x, y), preferring the newest, which is drawn on top.
    public func hit(_ x: Double, _ y: Double, radius: Double) -> String? {
        dots.last { ($0.x - x) * ($0.x - x) + ($0.y - y) * ($0.y - y) <= radius * radius }?.id
    }
}
