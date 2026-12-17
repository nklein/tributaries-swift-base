import AppKit
import SwiftBaseCore
import SwiftUI
import Testing
import TributariesKit
import TributariesUI

@testable import SwiftBaseComponents

@MainActor
final class RecordingSurfaces: SurfaceHost {
    var shown: [String: Surface.Role] = [:]
    func show(_ surface: Surface) { shown[surface.id] = surface.role }
    func remove(id: String) { shown[id] = nil }
}

private func frame(_ entries: [String: [Double]], seq: UInt64 = 1) -> Snapshot {
    Snapshot(seq: seq, time: 0, entries: Dictionary(uniqueKeysWithValues: entries.map { (.single($0.key), $0.value) }))
}

@MainActor
struct SpecTests {
    @Test func everyFactoryHasTwoNames() {
        let specs = makeSwiftBaseSpecs(surfaces: RecordingSurfaces())
        #expect(specs.map(\.name) == [
            "dots", "swift/dots", "plot", "swift/plot",
            "timeseries/single/1", "swift/timeseries/single/1", "pie/single/1", "swift/pie/single/1",
        ])
    }

    @Test func portsMatchThePythonComponents() {
        let specs = Dictionary(uniqueKeysWithValues: makeSwiftBaseSpecs(surfaces: RecordingSurfaces()).map { ($0.name, $0) })
        #expect(specs["dots"]?.input == nil && specs["dots"]?.output == PortSpec(.single, 2))
        #expect(specs["plot"]?.input == PortSpec(.single, 2) && specs["plot"]?.output == nil)
        #expect(specs["timeseries/single/1"]?.input == PortSpec(.single, 1))
        #expect(specs["pie/single/1"]?.input == PortSpec(.single, 1))
        #expect(specs.values.allSatisfy { $0.maxInstances == nil })
    }

    @Test func theSchemasAreOnesTheKitCanEnforce() throws {
        for schema in [dotsSchema, plotSchema, timeseriesSchema, pieSchema] { try checkSchema(schema) }
        // A host refuses repeated names, so this also checks they're all different.
        _ = try ComponentHost(specs: makeSwiftBaseSpecs(surfaces: RecordingSurfaces()))
    }

    @Test(arguments: ["dots", "swift/plot", "timeseries/single/1", "swift/pie/single/1"])
    func anInstanceShowsItsViewUntilItExits(name: String) async throws {
        let surfaces = RecordingSurfaces()
        let spec = try #require(makeSwiftBaseSpecs(surfaces: surfaces).first { $0.name == name })
        let behavior = await spec.make("\(name)#1")
        #expect(surfaces.shown == ["\(name)#1": name.hasSuffix("dots") ? .overlay : .content])
        await behavior.component.exit()
        #expect(surfaces.shown.isEmpty)
    }
}

struct DotsSourceTests {
    @Test func emitsEveryDotAndResetDeletesThem() throws {
        let dots = DotsSource(id: "dots#1")
        #expect(dots.advance(now: 0, inputs: []) == [:])
        dots.edit { $0.add(0.25, 0.5) }
        dots.edit { $0.add(0.1, 0.1) }
        #expect(dots.advance(now: 0, inputs: []) == [.single("d1"): [0.25, 0.5], .single("d2"): [0.1, 0.1]])
        dots.reset()
        #expect(dots.advance(now: 0, inputs: []) == [:])
        #expect(dots.edit { $0.add(0, 0) } == "d3")
    }

    @Test func theViewTransformIsDisplayOnly() {
        let dots = DotsSource(id: "dots#1")
        dots.edit { $0.add(0.5, 0.5) }
        dots.transform = ViewTransform(scale: 3, angle: 1, offset: CGVector(dx: 50, dy: -20))
        #expect(dots.advance(now: 0, inputs: []) == [.single("d1"): [0.5, 0.5]])
    }

    @Test func radiusFromConfiguration() throws {
        let dots = DotsSource(id: "dots#1")
        try dots.configure(try parseConfig(schema: dotsSchema, text: "{\"radius_px\": 20}"))
        #expect(dots.radius == 20)
    }
}

struct PlotSinkTests {
    @Test func keepsTheLatestPositionsAndTrails() throws {
        let plot = PlotSink(id: "plot#1")
        #expect(plot.picture(now: 0).positions == nil)
        try plot.configure(try parseConfig(schema: plotSchema, text: "{\"trail_s\": 10}"))
        plot.receive(frame(["w1": [0.1, 0.2], "w2": [0.5, 0.5]]))
        plot.receive(frame(["w1": [0.2, 0.3]], seq: 2))
        let picture = plot.picture(now: monotonicNow())
        #expect(picture.positions?.keys.sorted() == ["w1"])
        #expect(picture.trails["w1"]?.map(\.x) == [0.1, 0.2])
        plot.reset()
        #expect(plot.picture(now: monotonicNow()).trails["w1"]?.isEmpty == true)
    }

    @Test func threeSecondTrailsByDefault() throws {
        let plot = PlotSink(id: "plot#1")
        #expect(plot.picture(now: 0).look.trailSeconds == 3)
        try plot.configure(try parseConfig(schema: plotSchema, text: "{}"))
        #expect(plot.picture(now: 0).look.trailSeconds == 3)
    }

    @Test func noTrailsWhenTrailSecondsIsZero() throws {
        let plot = PlotSink(id: "plot#1")
        try plot.configure(try parseConfig(schema: plotSchema, text: "{\"trail_s\": 0}"))
        plot.receive(frame(["w1": [0.1, 0.2]]))
        #expect(plot.picture(now: monotonicNow()).trails.isEmpty)
    }
}

struct TimeseriesSinkTests {
    @Test func crossedYEndsAreRejected() throws {
        let ts = TimeseriesSink(id: "ts#1")
        #expect(throws: ConfigError.self) {
            try ts.configure(try parseConfig(schema: timeseriesSchema, text: "{\"y_min\": 5, \"y_max\": 1}"))
        }
        try ts.configure(try parseConfig(schema: timeseriesSchema, text: "{\"y_min\": 1, \"y_max\": 5}"))
        #expect(ts.picture(now: 0).look.yMin == 1)
    }

    @Test func linesSplitWhereAnIDWasMissingAndResetClears() {
        let ts = TimeseriesSink(id: "ts#1")
        #expect(ts.picture(now: monotonicNow()).lines == nil)
        ts.receive(frame(["w1": [1], "w2": [2]]))
        ts.receive(frame(["w1": [3]], seq: 2))
        ts.receive(frame(["w1": [4], "w2": [5]], seq: 3))
        let picture = ts.picture(now: monotonicNow())
        #expect(picture.lines?.map(\.id) == ["w1#0", "w2#0", "w2#1"])
        #expect(picture.open == ["w1", "w2"])
        #expect(picture.range.map { $0.lo < 1 && $0.hi > 5 } == true)
        ts.reset()
        #expect(ts.picture(now: monotonicNow()).lines == nil)
    }
}

struct PieSinkTests {
    @Test func slicesInIDOrder() throws {
        let pie = PieSink(id: "pie#1")
        #expect(pie.picture(now: 0) == nil)
        try pie.configure(try parseConfig(schema: pieSchema, text: "{\"smooth_s\": 0}"))
        pie.receive(frame(["w2": [3], "w1": [1]]))
        let picture = try #require(pie.picture(now: 1))
        #expect(picture.slices.map(\.id) == ["w1", "w2"])
        #expect(picture.slices.map(\.extent) == [90, 270])
        #expect(picture.total == 4)
        pie.receive(frame([:], seq: 2))
        #expect(pie.picture(now: 2)?.slices.isEmpty == true)
    }
}

/// Renders each view offscreen and counts pixels of an ID's hue. Set
/// SWIFT_BASE_TEST_IMAGES to a directory to save the images.
@MainActor
struct ViewTests {
    private func render(_ view: some View, _ name: String, width: CGFloat = 400, height: CGFloat = 400) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height).background(.black))
        renderer.scale = 1
        let bitmap = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        if let dir = ProcessInfo.processInfo.environment["SWIFT_BASE_TEST_IMAGES"] {
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
        return bitmap
    }

    private func pixels(_ bitmap: NSBitmapImageRep, of id: String) -> Int {
        let target = IDColor.hue(for: id)
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      c.saturationComponent > 0.4, c.brightnessComponent > 0.5
                else { continue }
                let d = abs(c.hueComponent - target)
                if min(d, 1 - d) < 0.03 { count += 1 }
            }
        }
        return count
    }

    @Test func dotsDrawsEachDotInItsColor() throws {
        let dots = DotsSource(id: "dots#1")
        #expect(pixels(try render(DotsCanvas(source: dots), "dots-empty.png"), of: "d1") == 0)
        dots.edit { $0.add(0.25, 0.25) }
        dots.edit { $0.add(0.75, 0.75) }
        let bitmap = try render(DotsCanvas(source: dots), "dots.png")
        #expect(pixels(bitmap, of: "d1") > 100)
        #expect(pixels(bitmap, of: "d2") > 100)
    }

    @Test func plotDrawsEachID() throws {
        let plot = PlotSink(id: "plot#1")
        plot.receive(frame(["w1": [0.25, 0.25], "w2": [0.75, 0.5]]))
        let bitmap = try render(PlotView(sink: plot), "plot.png")
        #expect(pixels(bitmap, of: "w1") > 50)
        #expect(pixels(bitmap, of: "w2") > 50)
    }

    @Test func pieDrawsASliceForEachID() throws {
        let pie = PieSink(id: "pie#1")
        try pie.configure(try parseConfig(schema: pieSchema, text: "{\"smooth_s\": 0}"))
        pie.receive(frame(["w1": [1], "w2": [3]]))
        let bitmap = try render(PieView(sink: pie), "pie.png")
        let (w1, w2) = (pixels(bitmap, of: "w1"), pixels(bitmap, of: "w2"))
        #expect(w1 > 1000 && w2 > 2 * w1)
    }

    @Test func timeseriesDrawsALineForEachID() async throws {
        let ts = TimeseriesSink(id: "ts#1")
        try ts.configure(try parseConfig(schema: timeseriesSchema, text: "{\"window_s\": 5}"))
        for n in 0..<5 {
            ts.receive(frame(["w1": [Double(n)], "w2": [Double(5 - n)]], seq: UInt64(n + 1)))
            try await Task.sleep(for: .milliseconds(30))
        }
        let bitmap = try render(TimeseriesView(sink: ts), "timeseries.png", width: 720, height: 360)
        #expect(pixels(bitmap, of: "w1") > 20)
        #expect(pixels(bitmap, of: "w2") > 20)
    }
}
