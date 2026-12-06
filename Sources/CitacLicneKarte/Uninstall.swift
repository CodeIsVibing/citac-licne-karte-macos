import AppKit

/// "Ukloni aplikaciju": removes everything the app put on this Mac, tells the server
/// (the license key is freed, we get an email), then moves the app to the Trash and quits.
/// The read list holds other people's personal data, so it is deleted, not trashed.
@MainActor
enum Uninstaller {
    struct Outcome { var firefoxLeft = false }

    /// Throws only when a package is active and the server cannot be told: the key would stay bound to this Mac.
    static func run() async throws -> Outcome {
        var outcome = Outcome()
        do { try await License.shared.reportRemoval() }
        catch where License.shared.package != nil {
            throw AppError("Server nije dostupan, pa licencni ključ ne bi bio oslobođen za drugi Mac. Povežite se na internet i pokušajte ponovo.")
        } catch {}

        SmartBox.shared.stop()
        CertificateAutoSelect.disable()
        await Task.detached { CardWatcherAgent.remove() }.value

        // Firefox module and policy belong to root: one password dialog, skipped when nothing is there
        let fx = FirefoxStatus.check()
        if fx.module || fx.policy {
            let cmd = "rm -rf " + Admin.shellQuote((FirefoxStatus.module as NSString).deletingLastPathComponent)
                + "; defaults delete /Library/Preferences/org.mozilla.firefox SecurityDevices 2>/dev/null; true"
            if case .failure = await Admin.run(cmd, prompt: "eIsprava uklanja podešavanje Firefox-a za ličnu kartu.") {
                outcome.firefoxLeft = true
            }
        }

        let fm = FileManager.default, lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
        let id = Bundle.main.bundleIdentifier ?? "rs.codeisvibing.citac-licne-karte"
        for path in [HistoryStore.dir.path, HistoryStore.legacyDir.path, DriverSettings.dir.path, DriverSettings.legacyDir.path, "Caches/\(id)", "HTTPStorages/\(id)", "Saved Application State/\(id).savedState"] {
            try? fm.removeItem(at: path.hasPrefix("/") ? URL(fileURLWithPath: path) : lib.appendingPathComponent(path))
        }
        UserDefaults.standard.removePersistentDomain(forName: id)
        UserDefaults.standard.synchronize()

        // Only a real .app goes to the Trash (a debug binary from the repo stays)
        let app = Bundle.main.bundleURL
        if app.pathExtension == "app" {
            tool("/usr/bin/pluginkit", ["-r", TokenDriverRegistration.appex])
            tool("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", ["-u", app.path])
            _ = try? await NSWorkspace.shared.recycle([app])
        }
        return outcome
    }

    private static func tool(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }
}
