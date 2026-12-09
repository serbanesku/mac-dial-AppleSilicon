import AppKit

/// Independent software shade: does not modify gamma tables or display firmware.
final class DisplayDimmer {
    private var shades: [UInt32: NSPanel] = [:]
    private var levels: [UInt32: Double] = [:]
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.reset() }
    }

    func adjust(by delta: Double) {
        guard let screen = OverlayPanel.screenUnderCursor(),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        let id = number.uint32Value
        let brightness = min(1, max(0.20, (levels[id] ?? 1) + delta))
        levels[id] = brightness
        if brightness >= 1 {
            shades.removeValue(forKey: id)?.orderOut(nil)
            return
        }
        let panel = shades[id] ?? makeShade()
        shades[id] = panel
        panel.setFrame(screen.frame, display: true)
        panel.alphaValue = CGFloat(1 - brightness)
        panel.orderFrontRegardless()
    }

    private func makeShade() -> NSPanel {
        let panel = OverlayPanel(size: NSSize(width: 1, height: 1))
        panel.backgroundColor = .black
        panel.isOpaque = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.ignoresMouseEvents = true
        return panel
    }

    func reset() {
        for panel in shades.values { panel.orderOut(nil) }
        shades.removeAll()
        levels.removeAll()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        reset()
    }
}
