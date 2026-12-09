import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AppProfilesView: View {
    @ObservedObject var store: SettingsStore
    @State private var selected: String?
    @State private var selectedMode: UUID?
    @State private var error = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Automatically switch profiles", isOn: $store.config.automaticProfiles)
            HStack {
                Text("Active profile: " + store.config.profileName).foregroundStyle(.secondary)
                Spacer()
                Button { importProfiles() } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                Menu {
                    Button("Export selected profile…") {
                        if let profile = store.config.profiles.first(where: { $0.id == selected }) {
                            exportProfiles([profile], filename: profile.name + ".macdial.json")
                        }
                    }.disabled(selected == nil)
                    Button("Export all profiles…") {
                        exportProfiles(store.config.profiles, filename: "MacDial-Profiles.json")
                    }.disabled(store.config.profiles.isEmpty)
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(store.config.profiles.isEmpty)
            }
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
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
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
    private struct ProfileArchive: Codable {
        let formatVersion: Int
        let profiles: [AppProfile]
    }

    private func exportProfiles(_ profiles: [AppProfile], filename: String) {
        error = ""
        message = ""
        guard !profiles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = filename.replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Local installation paths are not portable. Resolve icons again on import.
            let portable = profiles.map { profile -> AppProfile in
                var copy = profile
                copy.appPath = nil
                return copy
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(ProfileArchive(formatVersion: 1, profiles: portable))
            try data.write(to: url, options: .atomic)
            message = "Exported \(profiles.count) profile(s)."
        } catch {
            self.error = "Export failed: " + error.localizedDescription
        }
    }

    private func importProfiles() {
        error = ""
        message = ""
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 10_000_000 else { error = "Profile file is too large."; return }
            let archive = try JSONDecoder().decode(ProfileArchive.self, from: Data(contentsOf: url))
            guard archive.formatVersion == 1, !archive.profiles.isEmpty,
                  archive.profiles.count <= 1000 else {
                error = "Unsupported or empty profile archive."
                return
            }
            let ids = archive.profiles.map(\.bundleID)
            guard Set(ids).count == ids.count,
                  archive.profiles.allSatisfy({ profile in
                      !profile.bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      profile.bundleID != Bundle.main.bundleIdentifier &&
                      !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      profile.modes.count <= 200 &&
                      Set(profile.modes.map(\.id)).count == profile.modes.count &&
                      profile.modes.allSatisfy { mode in
                          [mode.rotate, mode.pressedRotate].allSatisfy {
                              $0.speed.isFinite && $0.speed >= 0.25 && $0.speed <= 4 &&
                              (1...12).contains($0.stepsPerAction) &&
                              ($0.scrollSmoothing.map { $0.isFinite && (0...1).contains($0) } ?? true)
                          }
                      }
                  }) else {
                error = "Invalid or duplicate application profile."
                return
            }
            let existing = Set(store.config.profiles.map(\.bundleID))
            let conflicts = ids.filter { existing.contains($0) }.count
            var replaceExisting = false
            if conflicts > 0 {
                let alert = NSAlert()
                alert.messageText = "\(conflicts) existing profile(s) match this archive"
                alert.informativeText = "Replace matching profiles with the imported settings, or keep existing profiles and import only new ones?"
                alert.addButton(withTitle: "Keep existing")
                alert.addButton(withTitle: "Replace matching")
                alert.addButton(withTitle: "Cancel")
                let response = alert.runModal()
                if response == .alertThirdButtonReturn { return }
                replaceExisting = response == .alertSecondButtonReturn
            }
            var merged = store.config.profiles
            var imported = 0
            var firstImported: String?
            for var profile in archive.profiles {
                let index = merged.firstIndex(where: { $0.id == profile.id })
                if index != nil && !replaceExisting { continue }
                profile.appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: profile.bundleID)?.path
                // Reassign mode UUIDs so imported tools cannot collide with global
                // modes or another application's tools. Preserve the selected tool.
                let oldSelection = profile.selectedModeID
                profile.selectedModeID = nil
                for i in profile.modes.indices {
                    let oldID = profile.modes[i].id
                    profile.modes[i].id = UUID()
                    if oldID == oldSelection { profile.selectedModeID = profile.modes[i].id }
                }
                if let index { merged[index] = profile } else { merged.append(profile) }
                imported += 1
                if firstImported == nil { firstImported = profile.id }
            }
            store.config.profiles = merged
            if let firstImported { selected = firstImported; selectedMode = nil }
            message = "Imported \(imported) profile(s). Existing unmatched profiles kept."
        } catch {
            self.error = "Import failed: " + error.localizedDescription
        }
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
