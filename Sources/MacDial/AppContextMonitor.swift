import AppKit

final class AppContextMonitor {
    private var token: NSObjectProtocol?
    private weak var settings: SettingsStore?
    init(settings: SettingsStore) {
        self.settings = settings
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            self?.activate(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        activate(NSWorkspace.shared.frontmostApplication)
    }
    private func activate(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        guard settings?.config.activeBundleID != app.bundleIdentifier else { return }
        settings?.config.activeBundleID = app.bundleIdentifier
    }
    deinit {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    }
}
