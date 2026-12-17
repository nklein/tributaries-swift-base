import SwiftBaseCore
import SwiftUI
import TributariesUI

#if os(macOS)
import AppKit
#endif

#if os(iOS)
let dotsHint = "tap to add a dot · drag to move it · long-press to delete it"
#else
let dotsHint = "click to add a dot · drag to move it · right-click to delete it"
#endif

/// The dots editor, on a clear background so it can lie over another view.
///
/// - Click or tap empty space to add a dot, and drag a dot to move it.
/// - Right-click or Control-click deletes on a Mac; a long press on iPad.
/// - The view pans, zooms, and rotates for display only, so it can be lined up
///   with what's beneath: a two-finger scroll or drag, or Option-drag, pans;
///   pinch or a mouse wheel zooms; and a two-finger twist rotates. Clicks go through the inverse, so
///   positions stay in the dots' own unit square. "Reset view" goes back.
///
/// Not double-click: clicking a dot and quickly grabbing it again would count.
struct DotsView: View {
    let source: DotsSource
    @Environment(\.isEnabled) private var isEnabled

    /// The gesture in progress.
    private enum Press {
        case moving(String)
        case panning(last: CGSize)
        case ignored
    }

    @State private var press: Press?
    /// The dot the press added and when, so a two-finger gesture that starts
    /// with one finger can take it back.
    @State private var added: (id: String, at: Date)?
    @State private var longPress: Task<Void, Never>?

    private var transform: Binding<ViewTransform> {
        Binding(get: { source.transform }, set: { source.transform = $0 })
    }

    var body: some View {
        GeometryReader { geometry in
            DotsCanvas(source: source)
            .contentShape(Rectangle())
            .gesture(drag(size: geometry.size), including: isEnabled ? .all : .subviews)
            .viewTransformGestures(transform, options: .init(pan: false, resetOnDoubleTap: false))
            .simultaneousGesture(MagnifyGesture().onChanged { _ in takeBackAccidentalDot() })
            .simultaneousGesture(RotateGesture().onChanged { _ in takeBackAccidentalDot() })
            #if os(iOS)
            .gesture(TwoFingerPan { delta in
                guard isEnabled else { return }
                takeBackAccidentalDot()
                source.transform = source.transform.panned(by: CGVector(dx: delta.width, dy: delta.height))
            })
            #endif
            #if os(macOS)
            .background {
                RightClickCatcher(enabled: isEnabled) { point in delete(at: point, size: geometry.size) }
            }
            #endif
            .overlay(alignment: .topTrailing) { resetButton }
        }
    }

    @ViewBuilder private var resetButton: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            if !source.transform.isIdentity {
                Button("Reset view") { source.transform = .identity }
                    .buttonStyle(.bordered)
                    .padding(8)
            }
        }
    }

    // MARK: Coordinates

    private func unit(_ point: CGPoint, size: CGSize) -> CGPoint {
        UnitSquare(size: size).toUnit(source.transform.invert(point))
    }

    private func screen(_ x: Double, _ y: Double, size: CGSize) -> CGPoint {
        source.transform.apply(UnitSquare(size: size).toView(CGPoint(x: x, y: y)))
    }

    /// The grab radius, in unit-square units.
    private func grabRadius(size: CGSize) -> Double {
        source.radius / (UnitSquare(size: size).scale * source.transform.scale)
    }

    private func hit(_ point: CGPoint, size: CGSize) -> String? {
        let p = unit(point, size: size)
        return source.model.hit(p.x, p.y, radius: grabRadius(size: size))
    }

    // MARK: Gestures

    private func drag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if press == nil { begin(at: value.startLocation, size: size) }
                switch press {
                case let .moving(id)?:
                    let p = unit(value.location, size: size)
                    source.edit { $0.move(id, p.x, p.y) }
                    if hypot(value.translation.width, value.translation.height) > 6 { longPress?.cancel() }
                case let .panning(last)?:
                    let delta = CGVector(dx: value.translation.width - last.width, dy: value.translation.height - last.height)
                    source.transform = source.transform.panned(by: delta)
                    press = .panning(last: value.translation)
                case .ignored?, nil:
                    break
                }
            }
            .onEnded { _ in
                press = nil
                longPress?.cancel()
                longPress = nil
            }
    }

    private func begin(at point: CGPoint, size: CGSize) {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) {
            press = .panning(last: .zero)
            return
        }
        if flags.contains(.control) {
            delete(at: point, size: size)
            press = .ignored
            return
        }
        #endif
        if let id = hit(point, size: size) {
            press = .moving(id)
            #if os(iOS)
            longPress = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, case .moving(id)? = press else { return }
                source.edit { $0.remove(id) }
                press = .ignored
            }
            #endif
        } else {
            let p = unit(point, size: size)
            let id = source.edit { $0.add(p.x, p.y) }
            added = (id, Date())
            press = .moving(id)
        }
    }

    private func delete(at point: CGPoint, size: CGSize) {
        guard let id = hit(point, size: size) else { return }
        source.edit { $0.remove(id) }
    }

    /// A pinch or twist begins with one finger down, which added a dot: take it back.
    private func takeBackAccidentalDot() {
        if let added, Date().timeIntervalSince(added.at) < 0.4 {
            source.edit { $0.remove(added.id) }
        }
        added = nil
        if case .moving? = press { press = .ignored }
        longPress?.cancel()
    }
}

/// The dots, drawn every frame: the part of `DotsView` with no input, so tests
/// can render it.
struct DotsCanvas: View {
    let source: DotsSource

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                _ = timeline.date  // redraw every frame
                draw(in: &context, size: size)
            }
        }
    }

    private func screen(_ x: Double, _ y: Double, size: CGSize) -> CGPoint {
        source.transform.apply(UnitSquare(size: size).toView(CGPoint(x: x, y: y)))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let model = source.model
        let r = source.radius
        let t = source.transform
        if !t.isIdentity {
            // Show where the unit square is, for lining it up with what's beneath.
            var square = Path()
            let corners = [(0.0, 0.0), (1, 0), (1, 1), (0, 1)].map { screen($0.0, $0.1, size: size) }
            square.addLines(corners)
            square.closeSubpath()
            context.stroke(square, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        if model.isEmpty {
            // Near the top, clear of the hint of whatever tab it's over, which is
            // in the middle.
            drawHint(dotsHint, in: &context, size: size, y: 24)
        }
        for dot in model.positions {
            let p = screen(dot.x, dot.y, size: size)
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(IDColor.color(for: dot.id)))
            context.draw(
                Text(dot.id).font(.system(size: 10)).foregroundStyle(hintColor),
                at: CGPoint(x: p.x, y: p.y + r + 2), anchor: .top
            )
        }
    }
}

#if os(iOS)
import UIKit

/// A two-finger drag, giving how far it moved since the last call.
struct TwoFingerPan: UIGestureRecognizerRepresentable {
    var onChange: (CGSize) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard let view = recognizer.view else { return }
        let t = recognizer.translation(in: view)
        recognizer.setTranslation(.zero, in: view)
        onChange(CGSize(width: t.x, height: t.y))
    }
}
#endif

#if os(macOS)
/// Hands right-clicks over a view to `onRightClick`, with the origin at the top
/// left, since SwiftUI has no right-click gesture. It sits behind the view and
/// takes only right-clicks.
struct RightClickCatcher: NSViewRepresentable {
    var enabled: Bool
    var onRightClick: @MainActor (CGPoint) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.enabled = enabled
        view.onRightClick = onRightClick
    }

    final class CatcherView: NSView {
        var enabled = true
        var onRightClick: (@MainActor (CGPoint) -> Void)?
        private var monitor: Any?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
                nonisolated(unsafe) let event = event
                let taken = MainActor.assumeIsolated { self?.take(event) ?? false }
                return taken ? nil : event
            }
        }

        private func take(_ event: NSEvent) -> Bool {
            guard enabled, event.window === window, !isHiddenOrHasHiddenAncestor else { return false }
            let point = convert(event.locationInWindow, from: nil)
            guard bounds.contains(point) else { return false }
            onRightClick?(point)
            return true
        }
    }
}
#endif
