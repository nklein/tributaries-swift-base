import Foundation
import SwiftUI
import TributariesKit

/// Seconds on a clock that never jumps, for trails, history, and easing.
func monotonicNow() -> Double {
    ProcessInfo.processInfo.systemUptime
}

/// The gray of hints and labels.
let hintColor = Color(white: 0.5)

/// A hint centered in a view, such as "waiting for frames".
/// Draws `text` centered across the view: in the middle, or with `y`, that far
/// from the top.
func drawHint(_ text: String, in context: inout GraphicsContext, size: CGSize, y: CGFloat? = nil) {
    context.draw(
        Text(text).font(.system(size: 12)).foregroundStyle(hintColor),
        at: CGPoint(x: size.width / 2, y: y ?? size.height / 2)
    )
}

/// Each ID's single value in a single/1 frame.
func singleValues(_ snapshot: Snapshot) -> [String: Double] {
    var values: [String: Double] = [:]
    for (key, v) in snapshot.entries {
        if case let .single(id) = key, let first = v.first { values[id] = first }
    }
    return values
}

/// Each ID's (x, y) in a single/2 frame.
func positions(_ snapshot: Snapshot) -> [String: (x: Double, y: Double)] {
    var out: [String: (x: Double, y: Double)] = [:]
    for (key, v) in snapshot.entries {
        if case let .single(id) = key, v.count >= 2 { out[id] = (v[0], v[1]) }
    }
    return out
}
