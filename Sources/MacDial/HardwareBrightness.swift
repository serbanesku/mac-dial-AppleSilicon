import AppKit
import Combine
import AppleSiliconDDC

/// Serial, coalesced DDC transport. Selects a unique external service, and
/// refuses to write until VCP 0x10 returns a plausible current/max pair.
final class HardwareBrightness: ObservableObject {
    static let shared = HardwareBrightness()
    @Published private(set) var status = "Not tested"
    @Published private(set) var percent: Int?
    private let queue = DispatchQueue(label: "macdial.ddc", qos: .userInitiated)
    private var pending: Double = 0
    private var busy = false
    private var probePending = false

    // All public methods and observable state are used on the main queue.
    func adjust(by delta: Double) {
        pending = max(-1, min(1, pending + delta))
        run()
    }

    func probe() {
        probePending = true
        run()
    }

    private func run() {
        guard !busy, probePending || pending != 0 else { return }
        busy = true
        let delta = pending
        pending = 0
        probePending = false
        status = "Communicating with monitor…"
        queue.async { [weak self] in
            let result = Self.perform(delta: delta)
            DispatchQueue.main.async {
                guard let self else { return }
                self.status = result.0
                self.percent = result.1
                self.busy = false
                if result.1 == nil { self.pending = 0 }
                self.run()
            }
        }
    }

    private static func perform(delta: Double) -> (String, Int?) {
        let services = AppleSiliconDDC.getIoregServicesForMatching()
            .filter { $0.service != nil && $0.location == "External" }
        let samsung = services.filter {
            $0.manufacturerID.uppercased() == "SAM" ||
            $0.productName.localizedCaseInsensitiveContains("Samsung")
        }
        let candidates = samsung.isEmpty ? services : samsung
        guard candidates.count == 1, let display = candidates.first else {
            return (candidates.isEmpty ? "No external DDC display detected" :
                    "Multiple eligible displays — disconnect others to test", nil)
        }
        let name = display.productName.isEmpty ? "External display" : display.productName
        guard let value = AppleSiliconDDC.read(service: display.service, command: 0x10),
              value.max > 0, value.current <= value.max else {
            return ("\(name): brightness read failed. Check DDC/CI and HDMI compatibility.", nil)
        }
        if delta == 0 {
            return ("\(name): DDC/CI ready", Int((Double(value.current) / Double(value.max) * 100).rounded()))
        }
        // Never set the display below 10%, unless it is already lower and
        // the user is increasing it. Respect the monitor's reported range.
        let minimum = min(Int(value.current), max(1, Int(ceil(Double(value.max) * 0.1))))
        let magnitude = max(1, Int((abs(delta) * Double(value.max)).rounded()))
        let target = UInt16(max(minimum, min(Int(value.max), Int(value.current) + (delta > 0 ? magnitude : -magnitude))))
        guard AppleSiliconDDC.write(service: display.service, command: 0x10, value: target) else {
            return ("\(name): brightness write failed", nil)
        }
        // Let the monitor settle, then report actual readback rather than an estimate.
        Thread.sleep(forTimeInterval: 0.12)
        guard let actual = AppleSiliconDDC.read(service: display.service, command: 0x10),
              actual.max > 0, actual.current <= actual.max else {
            return ("\(name): command sent; readback unavailable", nil)
        }
        return ("\(name): DDC/CI active", Int((Double(actual.current) / Double(actual.max) * 100).rounded()))
    }
}
