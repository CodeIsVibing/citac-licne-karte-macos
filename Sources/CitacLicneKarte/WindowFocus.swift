import AppKit
import SwiftUI

/// The main window: same place and size as when the app was last closed, and in front of every other app
/// at launch and when a card is inserted.
@MainActor
enum MainWindow {
    /// The main window, set when its view appears. SwiftUI renames the window's frame autosave on its own
    /// ("main"), so neither the name nor the autosave is relied on: the frame is saved here, on every move,
    /// resize and close, and put back when the window opens.
    private static weak var window: NSWindow?
    private static let frameKey = "mainWindowFrame"

    static func attach(_ w: NSWindow) {
        guard window !== w else { return }
        window = w
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame MainWindow")   // stale frame of v2.25–v2.27
        restore(w)
        let nc = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification, NSWindow.willCloseNotification] {
            nc.addObserver(forName: name, object: w, queue: .main) { _ in MainActor.assumeIsolated { save(w) } }
        }
        nc.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if let w = window { save(w) } }
        }
    }

    private static func save(_ w: NSWindow) {
        guard !w.styleMask.contains(.fullScreen), !w.isMiniaturized else { return }
        UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: frameKey)
    }

    /// Only onto a screen that is connected now: a frame on an unplugged second display is skipped
    /// (macOS then places the window on the main screen).
    private static func restore(_ w: NSWindow) {
        guard let saved = UserDefaults.standard.string(forKey: frameKey) else { return }
        let r = NSRectFromString(saved)
        guard r.width >= 400, r.height >= 300,
              NSScreen.screens.contains(where: { $0.visibleFrame.intersection(r).width >= 200 && $0.visibleFrame.intersection(r).height >= 150 })
        else { return }
        w.setFrame(r, display: true)
    }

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

/// Put in the main window's view: hands the window to MainWindow (frame memory) and brings it in front.
struct WindowMemory: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            MainWindow.attach(w)
            if !CommandLine.arguments.contains("--demo") { MainWindow.bringToFront() }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
