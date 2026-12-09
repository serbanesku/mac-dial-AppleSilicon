import AppKit
import Combine
import CoreGraphics

/// Software brightness, independent of external apps. Gamma preserves the
/// original per-channel calibration curves.
final class DisplayDimmer: ObservableObject {
    static let shared = DisplayDimmer()
    @Published private(set) var status = "Not tested"
    @Published private(set) var percent: Int?
    private struct Gamma {
        let red: [CGGammaValue]
        let green: [CGGammaValue]
        let blue: [CGGammaValue]
        let count: UInt32
    }
    private var originals: [UInt32: Gamma] = [:]
    private var levels: [UInt32: Double] = [:]
    private var targets: [UInt32: Double] = [:]
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.reset() })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.reset() })
    }

    private func capture(_ id: UInt32) -> Gamma? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 0, capacity <= 65536 else { return nil }
        var r = [CGGammaValue](repeating: 0, count: Int(capacity))
        var g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success,
              count > 0, count <= capacity else { return nil }
        return Gamma(red: Array(r.prefix(Int(count))), green: Array(g.prefix(Int(count))),
                     blue: Array(b.prefix(Int(count))), count: count)
    }

    func adjust(by delta: Double) {
        guard let screen = OverlayPanel.screenUnderCursor(),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let id = number.uint32Value
        if originals[id] == nil {
            guard let gamma = capture(id) else {
                status = "Gamma unavailable — try DDC/CI"; percent = nil; return
            }
            originals[id] = gamma
        }
        targets[id] = min(1, max(0.20, (targets[id] ?? levels[id] ?? 1) + delta))
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            timer = t
            RunLoop.main.add(t, forMode: .common)
        }
    }

    private func tick() {
        var active = false
        for (id, target) in targets {
            let old = levels[id] ?? 1
            let diff = target - old
            if abs(diff) < 0.0001 && levels[id] != nil { continue }
            let next = abs(diff) < 0.005 ? target : old + diff * 0.28
            guard apply(id, level: next) else {
                targets[id] = old
                status = "Brightness adjustment failed — try another method"
                percent = nil
                continue
            }
            levels[id] = next
            percent = Int((next * 100).rounded())
            status = "Gamma brightness active"
            if next != target { active = true }
        }
        if !active { timer?.invalidate(); timer = nil }
    }

    private func apply(_ id: UInt32, level: Double) -> Bool {
        guard let original = originals[id] else { return false }
        let scale = CGGammaValue(level)
        return CGSetDisplayTransferByTable(id, original.count,
            original.red.map { $0 * scale }, original.green.map { $0 * scale },
            original.blue.map { $0 * scale }) == .success
    }

    @discardableResult private func restore(_ id: UInt32) -> Bool {
        if let original = originals[id] {
            if CGSetDisplayTransferByTable(id, original.count, original.red, original.green, original.blue) != .success {
                return false
            }
            originals.removeValue(forKey: id)
        }
        levels.removeValue(forKey: id)
        targets.removeValue(forKey: id)
        return true
    }

    func reset() {
        timer?.invalidate(); timer = nil
        var success = true
        for id in Array(originals.keys) {
            if !restore(id) { success = false }
        }
        targets.removeAll()
        percent = success ? 100 : nil
        status = success ? "Software brightness restored" : "Gamma restore failed; check display color settings"
    }

    deinit {
        timer?.invalidate()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}
