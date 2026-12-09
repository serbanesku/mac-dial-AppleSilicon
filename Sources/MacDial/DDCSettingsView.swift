import SwiftUI

struct DDCSettingsView: View {
    @ObservedObject private var ddc = HardwareBrightness.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Hardware brightness", systemImage: "display")
                Spacer()
                if let percent = ddc.percent { Text("\(percent)%").monospacedDigit() }
            }
            Text(ddc.status).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Detect monitor") { ddc.probe() }
                Button("Dim −5%") { ddc.adjust(by: -0.05) }
                Button("Brighten +5%") { ddc.adjust(by: 0.05) }
            }
        }
    }
}
