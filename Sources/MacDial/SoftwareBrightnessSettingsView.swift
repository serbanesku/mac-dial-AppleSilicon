import SwiftUI

struct SoftwareBrightnessSettingsView: View {
    let method: BrightnessMethod
    @ObservedObject private var dimmer = DisplayDimmer.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(dimmer.status).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let percent = dimmer.percent { Text("\(percent)%").monospacedDigit() }
            }
            HStack {
                Button("Dim −10%") { dimmer.adjust(by: -0.10, method: method) }
                Button("Brighten +10%") { dimmer.adjust(by: 0.10, method: method) }
                Button("Restore brightness") { dimmer.reset() }
            }
            Text("Applies to the display under the pointer. Quit other brightness apps first.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
