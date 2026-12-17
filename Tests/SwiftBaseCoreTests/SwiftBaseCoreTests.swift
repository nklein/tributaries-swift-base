import Testing

@testable import SwiftBaseCore

// Ported from tributaries-base-components' tests/gui/: keep them in step.

private func ids(_ m: DotsModel) -> [String] { m.positions.map(\.id) }

struct DotsModelTests {
    @Test func idsCountUpAndAreNeverReused() {
        var model = DotsModel()
        let a = model.add(0.1, 0.1)
        let b = model.add(0.2, 0.2)
        model.remove(a)
        model.clear()
        let c = model.add(0.3, 0.3)
        #expect([a, b, c] == ["d1", "d2", "d3"])
        #expect(ids(model) == ["d3"])
        #expect(model.positions.first?.x == 0.3)
    }

    @Test func movingAndRemoving() {
        var model = DotsModel()
        let dot = model.add(0.1, 0.1)
        model.move(dot, 0.5, 0.6)
        model.move("nobody", 0.9, 0.9)  // ignored
        #expect(model.positions.count == 1)
        #expect(model.positions[0].x == 0.5 && model.positions[0].y == 0.6)
        model.remove(dot)
        model.remove(dot)  // ignored
        #expect(model.isEmpty)
    }

    @Test func hitFindsTheNewestDotWithinTheRadius() {
        var model = DotsModel()
        model.add(0.5, 0.5)
        let newer = model.add(0.51, 0.5)
        #expect(model.hit(0.505, 0.5, radius: 0.02) == newer)
        #expect(model.hit(0.9, 0.9, radius: 0.02) == nil)
    }
}

struct TrailsTests {
    @Test func keepRecentPointsAndForgetIDsThatLeave() {
        var trails = Trails()
        trails.add(0, ["a": (0.1, 0.1), "b": (0.5, 0.5)])
        trails.add(1, ["a": (0.2, 0.2), "b": (0.6, 0.6)])
        trails.add(2, ["a": (0.3, 0.3)])
        #expect(trails.path("a").map(\.x) == [0.1, 0.2, 0.3])
        #expect(trails.path("b").isEmpty)
        trails.prune(now: 2, keepSeconds: 1)
        #expect(trails.path("a").map(\.x) == [0.2, 0.3])
    }

    @Test func pruningKeepsTheLatestPoint() {
        var trails = Trails()
        trails.add(0, ["a": (0.1, 0.1)])
        trails.prune(now: 100, keepSeconds: 0)
        #expect(trails.path("a").map(\.x) == [0.1])
    }

    @Test func fadeToATenthAtTrailSeconds() {
        #expect(Trails.brightness(age: 0, trailSeconds: 3) == 1)
        #expect(abs(Trails.brightness(age: 1.5, trailSeconds: 3) - 0.55) < 1e-12)
        #expect(abs(Trails.brightness(age: 3, trailSeconds: 3) - 0.1) < 1e-12)
        #expect(abs(Trails.brightness(age: 10, trailSeconds: 3) - 0.1) < 1e-12)  // not pruned yet
    }

    @Test func timedPathKeepsEachPointsTime() {
        var trails = Trails()
        trails.add(0, ["a": (0.1, 0.1)])
        trails.add(1, ["a": (0.2, 0.2)])
        #expect(trails.timedPath("a").map(\.t) == [0, 1])
    }
}

private func flat(_ segments: [[History.Point]]) -> [[[Double]]] {
    segments.map { $0.map { [$0.t, $0.v] } }
}

struct HistoryTests {
    @Test func splitsALineWhereAnIDWasMissing() {
        var h = History()
        h.add(0, ["a": 1, "b": 5])
        h.add(1, ["a": 2])
        h.add(2, ["a": 3, "b": 6])
        #expect(flat(h.segments("a")) == [[[0, 1], [1, 2], [2, 3]]])
        #expect(flat(h.segments("b")) == [[[0, 5]], [[2, 6]]])
        #expect(h.isOpen("b"))
    }

    @Test func prunesToTheWindowKeepingOnePointBeforeIt() {
        var h = History()
        for t in 0..<10 { h.add(Double(t), ["a": Double(t)]) }
        h.prune(now: 9, keepSeconds: 3)
        #expect(flat(h.segments("a")) == [[[5, 5], [6, 6], [7, 7], [8, 8], [9, 9]]])
    }

    @Test func forgetsAnIDOnceItsLineScrollsOff() {
        var h = History()
        h.add(0, ["a": 1])
        h.add(1, [:])
        h.prune(now: 100, keepSeconds: 10)
        #expect(h.ids.isEmpty)
        #expect(h.valueRange == nil)
    }

    @Test func axisGrowsAtOnceAndShrinksSlowly() {
        var fit = AxisFit()
        #expect(fit.update((0, 10), dt: 0) == (0, 10))
        #expect(fit.update((0, 20), dt: 0.1) == (0, 20))
        var (_, hi) = fit.update((0, 10), dt: 0.1)
        #expect(19 < hi && hi < 20)
        for _ in 0..<1000 { (_, hi) = fit.update((0, 10), dt: 0.1) }
        #expect(abs(hi - 10) < 1e-6)
    }

    @Test func yRangePadsFitsAndRespectsConfiguredEnds() {
        #expect(yRange(fitLo: 0, fitHi: 100, yMin: nil, yMax: nil) == (-5, 105))
        #expect(yRange(fitLo: 0, fitHi: 100, yMin: 0, yMax: nil) == (0, 105))
        #expect(yRange(fitLo: 0, fitHi: 100, yMin: nil, yMax: 50) == (-5, 50))
        let (lo, hi) = yRange(fitLo: 7, fitHi: 7, yMin: nil, yMax: nil)
        #expect(lo < 7 && 7 < hi)
        #expect(yRange(fitLo: -3, fitHi: -1, yMin: 0, yMax: nil) == (0, 1))
    }

    @Test func spreadMovesOverlappingLabelsApart() {
        let out = spread([(100, 0, "b"), (100, 0, "a"), (300, 0, "c")], gap: 14)
        let ys = Dictionary(uniqueKeysWithValues: out.map { ($0.text, $0.y) })
        #expect(ys["b"]! - ys["a"]! == 14)
        #expect(ys["a"]! < 100 && 100 < ys["b"]!)
        #expect(spread([], gap: 14).isEmpty)
    }

    @Test func niceTicksAreRound() {
        #expect(niceTicks(0, 100) == [0, 20, 40, 60, 80, 100])
        #expect(niceTicks(-0.3, 0.3)[0] >= -0.3)
        #expect(niceTicks(5, 5) == [5])
    }

    @Test func tickLabels() {
        #expect(tickLabel(20) == "20")
        #expect(tickLabel(0) == "0")
        #expect(tickLabel(250_000) == "2.5e+05")
    }
}

struct SlicesTests {
    private func angles(_ s: Slices) -> [[String]] {
        s.angles.map { [$0.id, "\($0.start)", "\($0.extent)"] }
    }

    @Test func slicesAreSharesInIDOrder() {
        var s = Slices()
        s.set(["b": 3, "a": 1])
        s.ease(dt: 1, smoothSeconds: 0)
        #expect(angles(s) == [["a", "0.0", "90.0"], ["b", "90.0", "270.0"]])
        #expect(s.total == 4)
    }

    @Test func negativeValuesCountAsZero() {
        var s = Slices()
        s.set(["a": -5, "b": 2])
        s.ease(dt: 1, smoothSeconds: 0)
        #expect(s.angles.map(\.extent) == [0, 360])
    }

    @Test func slicesEaseAndGoneIDsShrinkAway() {
        var s = Slices()
        s.set(["a": 1, "b": 1])
        s.ease(dt: 10, smoothSeconds: 0.3)
        s.set(["a": 1])
        s.ease(dt: 0.1, smoothSeconds: 0.3)
        #expect(s.shown["b"].map { 0 < $0 && $0 < 0.5 } == true)
        s.ease(dt: 10, smoothSeconds: 0.3)
        #expect(s.shown["b"] == nil)
        #expect(s.angles.count == 1 && abs(s.angles[0].extent - 360) < 1e-9)
    }

    @Test func allZerosShowsNothing() {
        var s = Slices()
        s.set(["a": 0])
        s.ease(dt: 10, smoothSeconds: 0)
        #expect(s.angles.isEmpty)
    }
}
