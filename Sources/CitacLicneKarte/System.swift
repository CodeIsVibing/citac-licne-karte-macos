import AppKit
import PDFKit
import SwiftUI

enum Repo {
    static let slug = "CodeIsVibing/citac-licne-karte-macos"
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/\(slug)/main/install.sh | bash"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
}

// MARK: - Firefox login setup

struct FirefoxStatus: Equatable {
    static let app = URL(fileURLWithPath: "/Applications/Firefox.app")
    static let module = "/Library/Application Support/srb-id-pkcs11/libsrb-id-pkcs11.dylib"
    static let policy = "/Library/Preferences/org.mozilla.firefox.plist"

    var firefox = false
    var module = false
    var policy = false
    var systemDriver = false
    var ready: Bool { firefox && module && policy }

    /// The checks touch the disk and run pluginkit, so they never run on the main thread.
    static func checkInBackground() async -> FirefoxStatus {
        await Task.detached(priority: .utility) { check() }.value
    }

    static func check() -> FirefoxStatus {
        let fm = FileManager.default
        let devices = (NSDictionary(contentsOfFile: policy)?["SecurityDevices"] as? [String: Any])?["Add"] as? [String: String]
        return FirefoxStatus(firefox: fm.fileExists(atPath: app.path),
                             module: fm.fileExists(atPath: module),
                             policy: devices?.values.contains(module) == true,
                             systemDriver: TokenDriverRegistration.isRegistered())
    }
}

enum Admin {
    /// Runs a shell command as root behind the standard macOS password dialog.
    static func run(_ command: String, prompt: String) async -> Result<String, Error> {
        let script = "do shell script \(appleQuote(command)) with prompt \(appleQuote(prompt)) with administrator privileges"
        return await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let out = Pipe(), err = Pipe()
            p.standardOutput = out; p.standardError = err
            do { try p.run() } catch { return .failure(error) }
            p.waitUntilExit()
            let o = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            if p.terminationStatus == 0 { return .success(o) }
            if e.contains("-128") { return .failure(AdminError.cancelled) }
            return .failure(AdminError.failed(e.isEmpty ? o : e))
        }.value
    }

    private static func appleQuote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

enum AdminError: LocalizedError {
    case cancelled, failed(String)
    var errorDescription: String? {
        switch self {
        case .cancelled: return "Podešavanje je otkazano. Ništa nije promenjeno."
        case .failed(let m): return "Podešavanje nije uspelo: \(m.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }
}

enum FirefoxSetup {
    static func run() async -> Result<String, Error> {
        guard let script = Bundle.main.path(forResource: "setup-firefox", ofType: "sh") else {
            return .failure(AdminError.failed("Nedostaje setup-firefox.sh u aplikaciji."))
        }
        return await Admin.run("/bin/bash " + Admin.shellQuote(script),
                               prompt: "eIsprava podešava Firefox za prijavu ličnom kartom.")
    }

    static func open(_ url: String) {
        guard let u = URL(string: url) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        if FileManager.default.fileExists(atPath: FirefoxStatus.app.path) {
            NSWorkspace.shared.open([u], withApplicationAt: FirefoxStatus.app, configuration: cfg)
        } else {
            NSWorkspace.shared.open(u)
        }
    }
}

// MARK: - Updates

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, notes: String)
    case updating
    case failed(String)
}

/// Checks the latest GitHub release and installs it by re-running the GitHub installer.
@MainActor
final class Updater: ObservableObject {
    @Published var state: UpdateState = .idle
    private var lastCheck: Date?

    /// Automatic check: at launch and when the app comes back after 6 hours. Stays quiet on errors.
    func checkIfStale() async {
        if let lastCheck, Date().timeIntervalSince(lastCheck) < 6 * 3600 { return }
        await check(manual: false)
    }

    func check(manual: Bool) async {
        if case .updating = state { return }
        guard Repo.version != "dev" else {
            if manual { state = .failed("Razvojna verzija se ne ažurira preko GitHub-a.") }
            return
        }
        state = .checking
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Repo.slug)/releases/latest")!, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("eisprava/\(Repo.version)", forHTTPHeaderField: "User-Agent")
        guard let (data, rsp) = try? await URLSession.shared.data(for: req),
              (rsp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            state = manual ? .failed("Provera nije uspela. Proverite internet vezu i pokušajte ponovo.") : .idle
            return
        }
        lastCheck = Date()
        let v = tag.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        if v.compare(Repo.version, options: .numeric) == .orderedDescending {
            state = .available(version: v, notes: (json["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            state = manual ? .upToDate : .idle
        }
    }

    /// Re-runs the GitHub installer as this user (no password when the app is user-owned and
    /// Firefox is already set up). The installer exits with 3 when it needs administrator
    /// rights; then it runs again behind the macOS password dialog. Opens the new copy after.
    func update() async {
        let previous = state
        state = .updating
        let command = "set -o pipefail; export CITAC_NO_OPEN=1; " + Repo.installCommand
        let (code, output) = await Self.runAsUser(command)
        if code == 0 { relaunch(); return }
        guard code == 3 else {
            state = .failed("Ažuriranje nije uspelo: " + (output.split(separator: "\n").last.map(String.init) ?? "greška \(code)"))
            return
        }
        switch await Admin.run(command, prompt: "eIsprava instalira novu verziju sa GitHub-a.") {
        case .success: relaunch()
        case .failure(AdminError.cancelled): state = previous
        case .failure(let e): state = .failed(e.localizedDescription)
        }
    }

    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open " + Admin.shellQuote(Bundle.main.bundlePath)]
        try? p.run()
        NSApp.terminate(nil)
    }

    private static func runAsUser(_ command: String) async -> (Int32, String) {
        await Task.detached {
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = ["-c", command]
            p.standardOutput = pipe
            p.standardError = pipe
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return (-1, error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (p.terminationStatus, text)
        }.value
    }
}

// MARK: - PDF, print, files

/// An error with a message for the user.
struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Output {
    static let pageSize = CGSize(width: 595.28, height: 841.89) // A4

    @MainActor
    static func pdf(_ doc: CardDocument, cyrillic: Bool) -> Data {
        let renderer = ImageRenderer(content: PrintPage(doc: doc, cyrillic: cyrillic)
            .frame(width: pageSize.width, height: pageSize.height))
        let data = NSMutableData()
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: pageSize)
            guard let consumer = CGDataConsumer(data: data),
                  let ctx = CGContext(consumer: consumer, mediaBox: &box, [
                      kCGPDFContextTitle as String: doc.fullName,
                      kCGPDFContextCreator as String: "eIsprava",
                  ] as CFDictionary) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
        }
        return data as Data
    }

    static let autoPrintKey = "autoPrint"

    /// Text documents "Potpiši PDF" turns into PDF before signing (macOS text system, no extra software).
    static let textTypes = ["docx", "doc", "odt", "rtf", "rtfd", "txt", "md", "html", "htm"]

    @MainActor
    static func pdf(fromDocument url: URL) throws -> Data {
        let ext = url.pathExtension.lowercased()
        let text: NSAttributedString
        switch ext {
        case "txt", "md":
            // UTF-8 first; older Serbian Latin files are often Windows-1250
            let s = try (try? String(contentsOf: url, encoding: .utf8)) ?? String(contentsOf: url, encoding: .windowsCP1250)
            text = NSAttributedString(string: s, attributes: [.font: NSFont(name: "Helvetica", size: 11) ?? .systemFont(ofSize: 11)])
        default:
            let type: NSAttributedString.DocumentType = switch ext {
            case "docx": .officeOpenXML
            case "doc": .docFormat
            case "odt": .openDocument
            case "rtfd": .rtfd
            case "html", "htm": .html
            default: .rtf
            }
            text = try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
        }
        guard text.length > 0 else { throw AppError("Dokument „\(url.lastPathComponent)“ je prazan.") }
        return try pdf(text)
    }

    /// Paginates attributed text onto A4 pages.
    @MainActor
    static func pdf(_ text: NSAttributedString, margin: CGFloat = 56) throws -> Data {
        let t = NSMutableAttributedString(attributedString: text)
        // Text without a color would take the system text color, which is white in dark mode
        t.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: t.length)) { v, r, _ in
            if v == nil { t.addAttribute(.foregroundColor, value: NSColor.black, range: r) }
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: out) }
        let info = NSPrintInfo(dictionary: [.jobSavingURL: out])
        info.jobDisposition = .save
        info.paperSize = pageSize
        info.topMargin = margin; info.bottomMargin = margin; info.leftMargin = margin; info.rightMargin = margin
        info.horizontalPagination = .fit; info.verticalPagination = .automatic
        info.isHorizontallyCentered = false; info.isVerticallyCentered = false
        let width = pageSize.width - 2 * margin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        view.appearance = NSAppearance(named: .aqua)
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        view.textStorage?.setAttributedString(t)
        view.sizeToFit()
        keepTogether(view, pageHeight: pageSize.height - 2 * margin)
        let op = NSPrintOperation(view: view, printInfo: info)
        op.showsPrintPanel = false; op.showsProgressPanel = false
        guard op.run(), let data = try? Data(contentsOf: out), PDFDocument(data: data) != nil else {
            throw AppError("Dokument nije mogao da se pretvori u PDF.")
        }
        return data
    }

    /// Text marked with this attribute (the signature block of a contract) is not split over two pages.
    static let keepTogetherKey = NSAttributedString.Key("citacKeepTogether")

    /// Moves a marked block that would cross a page break to the top of the next page,
    /// by adding space before its first paragraph. ponytail: one block per document, enough for signatures.
    private static func keepTogether(_ view: NSTextView, pageHeight: CGFloat) {
        guard let storage = view.textStorage, let lm = view.layoutManager, let tc = view.textContainer else { return }
        var range = NSRange(location: NSNotFound, length: 0)
        storage.enumerateAttribute(keepTogetherKey, in: NSRange(location: 0, length: storage.length)) { v, r, stop in
            if v != nil { range = r; stop.pointee = true }
        }
        guard range.location != NSNotFound else { return }
        let rect = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: tc)
        let breakY = (floor(rect.minY / pageHeight) + 1) * pageHeight
        guard rect.maxY > breakY - 8, rect.height < pageHeight else { return }
        let first = (storage.string as NSString).paragraphRange(for: NSRange(location: range.location, length: 0))
        let style = ((storage.attribute(.paragraphStyle, at: first.location, effectiveRange: nil) as? NSParagraphStyle) ?? .default).mutableCopy() as! NSMutableParagraphStyle
        style.paragraphSpacingBefore += breakY - rect.minY + 4
        storage.addAttribute(.paragraphStyle, value: style, range: first)
        view.sizeToFit()
    }

    /// Print dialog for a ready PDF (contract), with the number of copies preset.
    @MainActor
    static func print(pdf data: Data, copies: Int = 1) {
        guard let pdf = PDFDocument(data: data) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.dictionary()[NSPrintInfo.AttributeKey.copies] = copies
        pdf.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false)?
            .runModal(for: NSApp.keyWindow ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// `instant`: straight to the default printer, no dialog (the "print on read" setting).
    /// Without a default printer the dialog is shown anyway, so the page is never lost silently.
    @MainActor
    static func print(_ doc: CardDocument, cyrillic: Bool, instant: Bool = false) {
        guard let pdf = PDFDocument(data: pdf(doc, cyrillic: cyrillic)) else { return }
        ProcessingLog.add("Štampa", doc)
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.jobDisposition = .spool
        guard let op = pdf.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: false) else { return }
        if instant && NSPrintInfo.defaultPrinter != nil {
            op.showsPrintPanel = false
            op.showsProgressPanel = false
            op.run()
        } else {
            op.runModal(for: NSApp.keyWindow ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
        }
    }

    /// Shows a save panel. Returns the saved URL.
    @MainActor @discardableResult
    static func save(_ data: Data, name: String, type: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name + "." + type
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { try data.write(to: url); ProcessingLog.add("Sačuvan fajl", who: url.lastPathComponent); return url } catch { return nil }
    }
}

// MARK: - CryptoTokenKit driver

/// Settings the sandboxed card driver can read: one plist in a folder of its own (the driver's
/// entitlement allows reading only that folder, never the read list or the member registry).
enum DriverSettings {
    static let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("eIsprava drajver", isDirectory: true)
    /// Folder of versions before 2.32 (app name "Čitač lične karte"); removed at launch.
    static let legacyDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Citac licne karte drajver", isDirectory: true)
    static let key = "publishSigning"

    /// The qualified signing certificate is published too (Acrobat, LibreOffice). Takes effect
    /// when the card is next inserted: the system keeps the token until the card is removed.
    static func setPublishSigning(_ on: Bool) {
        let fm = FileManager.default
        if Bundle.main.bundleURL.pathExtension == "app" { try? fm.removeItem(at: legacyDir) }
        guard on else { try? fm.removeItem(at: dir); return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try? PropertyListSerialization.data(fromPropertyList: [key: true], format: .xml, options: 0)
        try? data?.write(to: dir.appendingPathComponent("podesavanja.plist"), options: .atomic)
    }
}

enum TokenDriverRegistration {
    static let id = "rs.codeisvibing.citac-licne-karte.token"
    static var appex: String { Bundle.main.bundlePath + "/Contents/PlugIns/CitacToken.appex" }

    /// Registers the bundled card driver for the current user, so Safari, Chrome and Brave see the ID card.
    static func register() {
        guard FileManager.default.fileExists(atPath: appex) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        p.arguments = ["-a", appex]
        try? p.run()
    }

    /// True when macOS lists the driver as a smart card extension.
    static func isRegistered() -> Bool {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        p.arguments = ["-m", "-i", id]
        p.standardOutput = out
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains(id)
    }
}

// MARK: - Skip the certificate picker on eid.gov.rs

/// Makes browsers pick the ID card login certificate on eid.gov.rs by themselves,
/// so only the PIN is asked. Chromium browsers read the AutoSelectCertificateForUrls
/// policy from their preferences; Safari uses a keychain identity preference.
enum CertificateAutoSelect {
    static let key = "AutoSelectCertificateForUrls" as CFString
    static let chromium = ["com.brave.Browser", "com.google.Chrome", "com.microsoft.edgemac", "com.vivaldi.Vivaldi"]
    static let safariNames = ["https://prijavas.eid.gov.rs/", "prijavas.eid.gov.rs"]

    enum Failure: LocalizedError {
        case noCard
        var errorDescription: String? {
            "Sertifikat sa lične karte nije pronađen. Ubacite ličnu kartu u čitač, sačekajte par sekundi i pokušajte ponovo."
        }
    }

    static var isEnabled: Bool {
        CFPreferencesCopyAppValue(key, chromium[0] as CFString) != nil
    }

    /// The login identity from the card (published by the app's card driver).
    static func cardIdentity() -> (identity: SecIdentity, issuerCN: String)? {
        let q: [String: Any] = [kSecClass as String: kSecClassIdentity, kSecMatchLimit as String: kSecMatchLimitAll,
                                kSecReturnRef as String: true, kSecAttrAccessGroup as String: kSecAttrAccessGroupToken]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let ids = out as? [SecIdentity] else { return nil }
        for id in ids {
            var cert: SecCertificate?
            guard SecIdentityCopyCertificate(id, &cert) == errSecSuccess, let cert,
                  let cn = issuerCN(cert), cn.uppercased().contains("MUP") else { continue }
            return (id, cn)
        }
        return nil
    }

    static func issuerCN(_ cert: SecCertificate) -> String? {
        guard let v = SecCertificateCopyValues(cert, [kSecOIDX509V1IssuerName] as CFArray, nil) as? [String: Any],
              let issuer = v[kSecOIDX509V1IssuerName as String] as? [String: Any],
              let parts = issuer[kSecPropertyKeyValue as String] as? [[String: Any]] else { return nil }
        return parts.first { ($0[kSecPropertyKeyLabel as String] as? String) == (kSecOIDCommonName as String) }?[kSecPropertyKeyValue as String] as? String
    }

    /// Chromium browsers: a policy that matches any MUP card, no keychain involved.
    /// Safari: a keychain identity preference for ONE card. It is set for the first ID card read on
    /// this Mac, or for the card chosen with "Koristi karticu iz čitača" (`owner: true`). Cards of other
    /// people (clients, guests) never touch the keychain: macOS ties keychain access of an ad-hoc signed
    /// app to one exact build, so every write after an update asked for the keychain password.
    static func enable(owner: Bool = false) throws {
        guard let (identity, cn) = cardIdentity() else { throw Failure.noCard }
        let filter = try JSONSerialization.data(withJSONObject: ["pattern": "https://[*.]eid.gov.rs", "filter": ["ISSUER": ["CN": cn]]])
        let rule = String(decoding: filter, as: UTF8.self)
        for app in chromium {
            CFPreferencesSetAppValue(key, [rule] as CFArray, app as CFString)
            CFPreferencesAppSynchronize(app as CFString)
        }
        var cert: SecCertificate?
        SecIdentityCopyCertificate(identity, &cert)
        guard let cert, let serial = serial(cert) else { return }
        let stored = UserDefaults.standard.string(forKey: safariSerialKey)
        guard stored == nil || (owner && stored != serial) else { return }
        if safariNames.allSatisfy({ SecIdentitySetPreferred(identity, $0 as CFString, nil) == errSecSuccess }) {
            UserDefaults.standard.set(serial, forKey: safariSerialKey)
            UserDefaults.standard.set(SecCertificateCopySubjectSummary(cert) as String? ?? "", forKey: safariNameKey)
        }
    }

    static let safariSerialKey = "safariPreferredCertificate"
    static let safariNameKey = "safariPreferredName"

    static func serial(_ cert: SecCertificate) -> String? {
        (SecCertificateCopySerialNumberData(cert, nil) as Data?)?.base64EncodedString()
    }

    /// Name on the card Safari uses, nil when none was set by this app.
    static var safariCardName: String? {
        UserDefaults.standard.string(forKey: safariSerialKey) == nil ? nil : UserDefaults.standard.string(forKey: safariNameKey)
    }

    /// True when the card with this login certificate is the one Safari uses.
    static func isSafariCard(_ der: Data) -> Bool {
        guard let c = SecCertificateCreateWithData(nil, der as CFData) else { return false }
        return serial(c) == UserDefaults.standard.string(forKey: safariSerialKey)
    }

    /// Keychain queries for token items go through ctkd to the card and can take seconds.
    @discardableResult
    static func enableInBackground(owner: Bool = false) async -> Bool {
        await Task.detached(priority: .utility) { (try? enable(owner: owner)) != nil }.value
    }

    static func disable() {
        for app in chromium {
            CFPreferencesSetAppValue(key, nil, app as CFString)
            CFPreferencesAppSynchronize(app as CFString)
        }
        for name in safariNames { SecIdentitySetPreferred(nil, name as CFString, nil) }
        UserDefaults.standard.removeObject(forKey: safariSerialKey)
        UserDefaults.standard.removeObject(forKey: safariNameKey)
    }
}

// MARK: - Rename from "Čitač lične karte" (2.32)

/// Versions before 2.32 lived in "/Applications/Čitač lične karte.app". When such a version updates
/// itself, the installer leaves a link at the old path, because the old app reopens that path after
/// the update. The new app removes the link once it runs.
enum LegacyApp {
    static let path = "/Applications/Čitač lične karte.app"

    static func cleanUp() {
        let fm = FileManager.default
        guard Bundle.main.bundleURL.pathExtension == "app",
              let target = try? fm.destinationOfSymbolicLink(atPath: path) else { return }
        let resolved = URL(fileURLWithPath: target, relativeTo: URL(fileURLWithPath: "/Applications")).standardizedFileURL.path
        if resolved == Bundle.main.bundleURL.standardizedFileURL.path { try? fm.removeItem(atPath: path) }
    }
}

// MARK: - Open the app when a card is inserted

/// Installs the per-user LaunchAgent that runs the bundled card watcher
/// (Contents/Helpers/eisprava-card-watcher). No password needed.
enum CardWatcherAgent {
    static let label = "rs.eisprava.card-watcher"
    /// Agent of versions before 2.32 (app name "Čitač lične karte"); removed at launch.
    static let legacyLabel = "rs.citac-licne-karte-macos.card-watcher"
    static var enabled: Bool { UserDefaults.standard.object(forKey: "openOnCardInsert") as? Bool ?? true }
    static var helper: String { Bundle.main.bundlePath + "/Contents/Helpers/eisprava-card-watcher" }
    static func plist(_ label: String = label) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var plist: URL { plist() }

    /// Called at launch and when the setting changes. Restarts the agent so an updated helper is used.
    static func apply() {
        Task.detached(priority: .utility) {
            let domain = "gui/\(getuid())"
            launchctl(["bootout", "\(domain)/\(legacyLabel)"])
            try? FileManager.default.removeItem(at: plist(legacyLabel))
            launchctl(["bootout", "\(domain)/\(label)"])
            guard enabled, FileManager.default.isExecutableFile(atPath: helper) else {
                try? FileManager.default.removeItem(at: plist)
                return
            }
            let agent: [String: Any] = [
                "Label": label,
                "ProgramArguments": [helper],
                "RunAtLoad": true,
                "KeepAlive": true,
                "ProcessType": "Background",
                "LimitLoadToSessionType": "Aqua",
            ]
            try? FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = try? PropertyListSerialization.data(fromPropertyList: agent, format: .xml, options: 0),
                  (try? data.write(to: plist)) != nil else { return }
            launchctl(["bootstrap", domain, plist.path])
        }
    }

    /// Stops the agent and deletes its plist (app removal).
    static func remove() {
        for l in [label, legacyLabel] {
            launchctl(["bootout", "gui/\(getuid())/\(l)"])
            try? FileManager.default.removeItem(at: plist(l))
        }
    }

    private static func launchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}
