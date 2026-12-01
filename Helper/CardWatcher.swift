// citac-licne-karte-macos-card-watcher
// Tiny background agent (LaunchAgent rs.citac-licne-karte-macos.card-watcher).
// Opens "Čitač lične karte" and brings it to the front when a card is inserted, also when the
// app already runs in the background, so people see right away that the card is being read.
// Event driven (KVO on smart card slots), no polling. Turned off with the app's menu setting.
import AppKit
import CryptoTokenKit

// The helper lives in <App>.app/Contents/Helpers/
let appURL = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

final class Watcher {
    private let manager = TKSmartCardSlotManager.default
    private var namesObs: NSKeyValueObservation?
    private var slotObs: [String: NSKeyValueObservation] = [:]
    private var lastState: [String: TKSmartCardSlot.State] = [:]

    func start() {
        guard let manager else { FileHandle.standardError.write(Data("no smart card access\n".utf8)); exit(1) }
        namesObs = manager.observe(\.slotNames, options: [.initial, .new]) { [weak self] m, _ in
            DispatchQueue.main.async { self?.sync(m.slotNames) }
        }
    }

    private func sync(_ names: [String]) {
        for gone in Set(slotObs.keys).subtracting(names) { slotObs[gone] = nil; lastState[gone] = nil }
        for name in names where slotObs[name] == nil {
            manager?.getSlot(withName: name) { [weak self] slot in
                guard let slot else { return }
                DispatchQueue.main.async { self?.watch(name, slot) }
            }
        }
    }

    private func watch(_ name: String, _ slot: TKSmartCardSlot) {
        lastState[name] = slot.state  // a card already inside at login does not open the app
        slotObs[name] = slot.observe(\.state, options: [.new]) { [weak self] s, _ in
            let state = s.state
            DispatchQueue.main.async { self?.changed(name, state) }
        }
    }

    private func changed(_ name: String, _ state: TKSmartCardSlot.State) {
        let before = lastState[name]
        lastState[name] = state
        guard state == .validCard || state == .probing, before == .empty || before == .missing else { return }
        // A running app gets a reopen event: SwiftUI shows its window again if it was closed.
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg)
    }
}

let watcher = Watcher()
watcher.start()
RunLoop.main.run()
