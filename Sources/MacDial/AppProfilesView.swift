import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AppProfilesView: View {
    @ObservedObject var store: SettingsStore
    @State private var selected: String?
    @State private var selectedMode: UUID?
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Automatically switch profiles", isOn: $store.config.automaticProfiles)
            Text("Active profile: " + store.config.profileName).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 12) {
                VStack {
                    List(selection: $selected) {
                        ForEach(store.config.profiles) { profile in
                            HStack(spacing: 8) {
                                ProfileAppIcon(profile: profile, size: 22)
                                Text(profile.name).lineLimit(1)
                            }.tag(profile.id)
                        }
                    }
                    HStack {
                        Button { addApp() } label: { Image(systemName: "plus") }
                        Button {
                            store.config.profiles.removeAll { $0.id == selected }
                            selected = nil
                        } label: { Image(systemName: "minus") }.disabled(selected == nil)
                        Spacer()
                    }
                }.frame(width: 170)
                if let id = selected, let profile = profileBinding(id) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            ProfileAppIcon(profile: profile.wrappedValue, size: 40)
                            Text(profile.wrappedValue.name).font(.headline)
                        }
                        Toggle("Enable profile", isOn: profile.enabled)
                        Toggle("Include global tools", isOn: profile.includeGlobal)
                        HStack {
                            Picker("Tool", selection: $selectedMode) {
                                Text("Choose a tool").tag(UUID?.none)
                                ForEach(profile.wrappedValue.modes) { mode in
                                    Text(mode.name).tag(Optional(mode.id))
                                }
                            }
                            Button {
                                let mode = DialMode(name: "New Tool", icon: "keyboard",
                                    rotate: RotationBinding(.customShortcut))
                                var p = profile.wrappedValue
                                p.modes.append(mode)
                                profile.wrappedValue = p
                                selectedMode = mode.id
                            } label: { Image(systemName: "plus") }
                            Button {
                                var p = profile.wrappedValue
                                p.modes.removeAll { $0.id == selectedMode }
                                profile.wrappedValue = p
                                selectedMode = nil
                            } label: { Image(systemName: "minus") }.disabled(selectedMode == nil)
                        }
                        if let modeID = selectedMode, let mode = modeBinding(id, modeID) {
                            ModeEditor(mode: mode, store: store).id(modeID)
                        } else {
                            Text("Add a tool to assign its rotation and press shortcuts.").foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                } else {
                    Text("Add an application to create its own dial tools.").foregroundStyle(.secondary)
                    Spacer()
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        }
        .padding()
        .navigationTitle("App Profiles")
        .onChange(of: selected) { _, _ in selectedMode = nil }
    }
    private func profileBinding(_ id: String) -> Binding<AppProfile>? {
        guard let fallback = store.config.profiles.first(where: { $0.id == id }) else { return nil }
        return Binding(get: { store.config.profiles.first { $0.id == id } ?? fallback },
                       set: { value in
            if let i = store.config.profiles.firstIndex(where: { $0.id == id }) {
                store.config.profiles[i] = value
            }
        })
    }
    private func modeBinding(_ profileID: String, _ modeID: UUID) -> Binding<DialMode>? {
        guard let profile = profileBinding(profileID),
              let fallback = profile.wrappedValue.modes.first(where: { $0.id == modeID }) else { return nil }
        return Binding(get: { profile.wrappedValue.modes.first { $0.id == modeID } ?? fallback },
                       set: { value in
            var p = profile.wrappedValue
            if let i = p.modes.firstIndex(where: { $0.id == modeID }) {
                p.modes[i] = value
                profile.wrappedValue = p
            }
        })
    }
    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        guard id != Bundle.main.bundleIdentifier else { error = "Choose another application."; return }
        error = ""
        if !store.config.profiles.contains(where: { $0.id == id }) {
            store.config.profiles.append(AppProfile(bundleID: id, name: url.deletingPathExtension().lastPathComponent, appPath: url.path))
        } else if let index = store.config.profiles.firstIndex(where: { $0.id == id }) {
            store.config.profiles[index].appPath = url.path
        }
        selected = id
    }
}

// Resolve the installed application's real icon, including pre-existing profiles
// that do not yet have a stored path. Missing apps retain a generic icon.
private struct ProfileAppIcon: View {
    let profile: AppProfile
    let size: CGFloat

    private var appIcon: NSImage {
        if let path = profile.appPath,
           Bundle(path: path)?.bundleIdentifier == profile.bundleID {
            return NSWorkspace.shared.icon(forFile: path)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: profile.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    var body: some View {
        Image(nsImage: appIcon)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
