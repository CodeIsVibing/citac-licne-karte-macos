import AppKit
import SwiftUI

/// The main window: same place and size as when the app was last closed, and in front of every other app
/// at launch and when a card is inserted.
@MainActor
enum MainWindow {
    static let autosaveName = "MainWindow"
    private static var window: NSWindow? { NSApp.windows.first { $0.frameAutosaveName == autosaveName } }

    /// Brings the app and its window in front of all other apps.
    static func bringToFront() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard let w = window else { return }
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless()
    }

    /// A card was inserted. While the user works in another program's form (⌃⌥V in the last 10 minutes)
    /// or with the floating guest window, the app stays behind, so typing goes where the user is.
    /// ponytail: fixed 10-minute window, a setting if users ask.
    static func cardInserted() {
        guard UserDefaults.standard.object(forKey: "openOnCardInsert") as? Bool ?? true else { return }
        if let last = AutoType.shared.lastTyped, Date().timeIntervalSince(last) < 600 { return }
        if GuestPanel.isVisible { return }
        bringToFront()
    }
}

/// Put in the main window's view: restores its saved frame once, then macOS saves every move and resize.
struct WindowMemory: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window, w.frameAutosaveName != MainWindow.autosaveName else { return }
            w.setFrameUsingName(MainWindow.autosaveName)
            w.setFrameAutosaveName(MainWindow.autosaveName)
            if !CommandLine.arguments.contains("--demo") { MainWindow.bringToFront() }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
