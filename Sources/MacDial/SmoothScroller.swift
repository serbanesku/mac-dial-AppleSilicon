import Foundation
import AppKit

/// Distributes each requested pixel distance over short animation frames.
/// No idle timer, no global mouse interception, no synthetic momentum phases.
final class SmoothScroller {
    private var timer: Timer?
    private var x = 0.0
    private var y = 0.0
    private var fraction = 0.25

    func add(vertical: Int32, horizontal: Int32, smoothing: Double) {
        let dx = Double(horizontal), dy = Double(vertical)
        if (dx != 0 && (x * dx < 0 || y != 0)) ||
           (dy != 0 && (y * dy < 0 || x != 0)) { cancel() }
        x = max(-2000, min(2000, x + dx))
        y = max(-2000, min(2000, y + dy))
        fraction = 0.55 - 0.40 * min(1, max(0, smoothing))
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            timer = t
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func tick() {
        func step(_ value: Double) -> Double {
            guard abs(value) >= 1 else { return 0 }
            return value > 0 ? max(1, floor(value * fraction)) : min(-1, ceil(value * fraction))
        }
        let dx = step(x), dy = step(y)
        if dx == 0 && dy == 0 { cancel(); return }
        x -= dx; y -= dy
        InputSynth.scroll(vertical: Int32(dy), horizontal: Int32(dx))
        if abs(x) < 1 && abs(y) < 1 { cancel() }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        x = 0; y = 0
    }
    deinit { timer?.invalidate() }
}
