import AppKit
import Combine
import CoreGraphics

/// Software brightness, independent of external apps. Gamma preserves the
/// original per-channel calibration curves; a shade is a separate explicit mode.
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
    private var shades: [UInt32: NSPanel] = [:]
    private var levels: [UInt32: Double] = [:]
    private var targets: [UInt32: Double] = [:]
    private var methods: [UInt32: BrightnessMethod] = [:]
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

    func adjust(by delta: Double, method: BrightnessMethod) {
        guard method == .gamma || method == .software else { return }
        guard let screen = OverlayPanel.screenUnderCursor(),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let id = number.uint32Value
        if let prior = methods[id], prior != method {
            guard restore(id) else { status = "Restore failed; reset display colors before switching methods"; return }
        }
        if method == .gamma, originals[id] == nil {
            guard let gamma = capture(id) else {
                status = "Gamma unavailable — try Screen shade"; percent = nil; return
            }
            originals[id] = gamma
        }
        methods[id] = method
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
            guard let method = methods[id] else { continue }
            let old = levels[id] ?? 1
            let diff = target - old
            if abs(diff) < 0.0001 && levels[id] != nil { continue }
            let next = abs(diff) < 0.005 ? target : old + diff * 0.28
            guard apply(id, level: next, method: method) else {
                targets[id] = old
                status = "Brightness adjustment failed — try another method"
                percent = nil
                continue
            }
            levels[id] = next
            percent = Int((next * 100).rounded())
            status = method == .gamma ? "Gamma brightness active" : "Screen shade active"
            if next != target { active = true }
        }
        if !active { timer?.invalidate(); timer = nil }
    }

    private func apply(_ id: UInt32, level: Double, method: BrightnessMethod) -> Bool {
        if method == .gamma {
            guard let original = originals[id] else { return false }
            let scale = CGGammaValue(level)
            return CGSetDisplayTransferByTable(id, original.count,
                original.red.map { $0 * scale }, original.green.map { $0 * scale },
                original.blue.map { $0 * scale }) == .success
        }
        if level >= 1 { shades.removeValue(forKey: id)?.orderOut(nil); return true }
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }) else { return false }
        let panel = shades[id] ?? makeShade()
        shades[id] = panel
        panel.setFrame(screen.frame, display: true)
        panel.contentView?.alphaValue = CGFloat(1 - level)
        panel.orderFrontRegardless()
        return true
    }

    private func makeShade() -> NSPanel {
        let panel = OverlayPanel(size: NSSize(width: 1, height: 1))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.stationary, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.alphaValue = 0
        panel.contentView = view
        panel.ignoresMouseEvents = true
        return panel
    }

    @discardableResult private func restore(_ id: UInt32) -> Bool {
        if let original = originals[id] {
            if CGSetDisplayTransferByTable(id, original.count, original.red, original.green, original.blue) != .success {
                return false
            }
            originals.removeValue(forKey: id)
        }
        shades.removeValue(forKey: id)?.orderOut(nil)
        levels.removeValue(forKey: id)
        targets.removeValue(forKey: id)
        methods.removeValue(forKey: id)
        return true
    }

    func reset() {
        timer?.invalidate(); timer = nil
        var success = true
        for id in Set(originals.keys).union(shades.keys).union(methods.keys) {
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
