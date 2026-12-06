import SwiftUI
import CryptoKit
import IOKit

/// 30-day trial and license keys. Reading, display, print, PDF and copying stay free forever;
/// the rest needs the trial or a package. The server (worker/src/license.js) answers with a token
/// signed by Ed25519, checked here with the built-in public key, so the app works offline.
@MainActor
final class License: ObservableObject {
    static let shared = License()
    static let server = URL(string: "https://citac-licne-karte-kontakt.akl-okidac.workers.dev/licenca/")!
    /// "Moja licenca": package, expiry, the Mac the key is on, and freeing it from a Mac that is gone.
    static let pageURL = URL(string: "https://citac-licne-karte-kontakt.akl-okidac.workers.dev/licenca")!
    static let packagesURL = URL(string: "https://queenofcompass.com/eisprava/")!   // TODO: page does not exist yet
    private nonisolated static let publicKey = try! Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "41w/ol75MxteF1VA/XnBuj2EvJK8sVlRRdF6QOfTb6U=")!)
    static let trialDays = 30

    enum Package: String, Comparable {
        case licni, poslovni
        var title: String { self == .licni ? "Lični" : "Poslovni" }
        static func < (a: Package, b: Package) -> Bool { a == .licni && b == .poslovni }
    }

    enum Feature {
        case sign, verify, contracts, pin, reminder, ePorezi          // Lični
        case batchSign, guest, autoPrint, history, export, forms, autoType, members, vehicles  // Poslovni
        var package: Package {
            switch self {
            case .sign, .verify, .contracts, .pin, .reminder, .ePorezi: .licni
            default: .poslovni
            }
        }
        var title: String {
            switch self {
            case .sign: "Potpis dokumenata"
            case .verify: "Provera potpisa"
            case .contracts: "Ugovori"
            case .pin: "Promena PIN-a"
            case .reminder: "Podsetnik za sertifikat i registraciju vozila"
            case .ePorezi: "ePorezi bez programa SmartBox"
            case .batchSign: "Potpis više dokumenata odjednom"
            case .guest: "Prijava gosta"
            case .autoPrint: "Štampa odmah po čitanju kartice"
            case .history: "Lista očitanih"
            case .export: "Izvoz u Excel"
            case .forms: "Obrasci za firme"
            case .autoType: "Upiši u formu (⌃⌥V)"
            case .members: "Evidencija članova"
            case .vehicles: "Evidencija vozila"
            }
        }
    }

    struct Token: Codable, Equatable {
        let mac: String
        let trialStart: TimeInterval
        let issued: TimeInterval
        var key: String?
        var pkg: String?
        var until: TimeInterval?
    }

    @Published private(set) var token: Token?
    @Published var busy = false

    private init() {
        // First launch on this Mac, kept locally: the trial counts even before the server answers
        if UserDefaults.standard.object(forKey: "firstLaunch") == nil { UserDefaults.standard.set(Date(), forKey: "firstLaunch") }
        token = UserDefaults.standard.string(forKey: "licenseToken").flatMap(Self.verify)
    }

    // MARK: State

    var trialStart: Date {
        let local = UserDefaults.standard.object(forKey: "firstLaunch") as? Date ?? Date()
        guard let token else { return local }
        return min(local, Date(timeIntervalSince1970: token.trialStart))
    }
    /// Never earlier than the last server answer: turning the clock back does not extend the trial or a package.
    var now: Date { max(Date(), token.map { Date(timeIntervalSince1970: $0.issued) } ?? .distantPast) }
    var trialDaysLeft: Int {
        let used = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: trialStart), to: Calendar.current.startOfDay(for: now)).day ?? 0
        return max(0, Self.trialDays - used)
    }
    /// The server keeps the trial start per Mac, so reinstalling or deleting the preferences does not
    /// start a new trial. Without any server answer the trial runs only `offlineGraceDays` from the first launch.
    /// ponytail: grace is local, so a Mac that never reaches the server could reset it by deleting preferences; acceptable for 2 days.
    static let offlineGraceDays = 2
    var inTrial: Bool {
        guard token != nil else {
            let used = Calendar.current.dateComponents([.day], from: trialStart, to: Date()).day ?? 0
            return used < Self.offlineGraceDays
        }
        return trialDaysLeft > 0
    }

    var package: Package? {
        guard let t = token, t.mac == Self.macID, let p = t.pkg.flatMap(Package.init), let u = t.until,
              Date(timeIntervalSince1970: u) > now else { return nil }
        return p
    }
    var validUntil: Date? { package == nil ? nil : token?.until.map { Date(timeIntervalSince1970: $0) } }
    var key: String? { package == nil ? nil : token?.key }

    func allows(_ f: Feature) -> Bool {
        // --demo shows everything (screenshots); --demo --free shows the free version after the trial
        if CommandLine.arguments.contains("--demo") && !CommandLine.arguments.contains("--free") || inTrial { return true }
        return (package ?? .licni) >= f.package && package != nil
    }

    /// Trial countdown color: green 30 to 16 days, orange 15 to 6, red 5 to 0. Nil outside the trial.
    nonisolated static func trialColor(_ days: Int) -> Color { days > 15 ? .green : days > 5 ? .orange : .red }
    var statusColor: Color? { package == nil && inTrial ? Self.trialColor(trialDaysLeft) : nil }

    /// One line for the sidebar.
    var status: String {
        if let p = package { return "Paket \(p.title)" }
        if token == nil && !inTrial { return "Proba čeka internet vezu" }
        if inTrial { return "Proba: još \(trialDaysLeft) \(trialDaysLeft == 1 ? "dan" : "dana")" }
        return "Besplatna verzija"
    }

    // MARK: Server

    /// Refreshes the token at most once a day (and at once when asked); offline keeps the old one.
    func refresh(force: Bool = false) async {
        let last = UserDefaults.standard.object(forKey: "licenseChecked") as? Date ?? .distantPast
        guard force || Date().timeIntervalSince(last) > 86400 else { return }
        if let t = try? await call("stanje", key: token?.key) {
            set(t)
            UserDefaults.standard.set(Date(), forKey: "licenseChecked")
        }
    }

    func activate(_ key: String) async throws {
        busy = true; defer { busy = false }
        let t = try await call("aktiviraj", key: key)
        set(t)
        if package == nil { throw AppError("Ključ je prihvaćen, ali paket nije aktivan. Pišite nam iz „Predlog ili poruka“.") }
    }

    func deactivate() async throws {
        busy = true; defer { busy = false }
        set(try await call("odjavi", key: token?.key))
    }

    /// Tells the server this Mac removed the app: the key is freed for another Mac and we get an email.
    /// The trial start stays on the server, so reinstalling does not start a new trial.
    func reportRemoval() async throws {
        _ = try await call("obrisi", key: token?.key)
    }

    private func set(_ t: Token?) {
        guard let t else { return }
        token = t
    }

    private func call(_ action: String, key: String?) async throws -> Token? {
        var req = URLRequest(url: Self.server.appendingPathComponent(action), timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Device data for the trial overview: model, macOS and app version, nothing personal
        let model = await Task.detached { Support.macModel }.value
        req.httpBody = try JSONSerialization.data(withJSONObject: ["mac": Self.macID, "key": key ?? "", "version": Repo.version,
                                                                   "os": ProcessInfo.processInfo.operatingSystemVersionString, "model": model])
        let data: Data
        do { (data, _) = try await URLSession.shared.data(for: req) }
        catch { throw AppError("Server nije dostupan. Proverite internet vezu i pokušajte ponovo.") }
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if action == "obrisi", obj?["ok"] as? Bool == true { return nil }
        guard obj?["ok"] as? Bool == true, let raw = obj?["token"] as? String else {
            throw AppError(obj?["error"] as? String ?? "Server nije prihvatio zahtev.")
        }
        guard let t = Self.verify(raw), t.mac == Self.macID else { throw AppError("Odgovor servera nije ispravan.") }
        UserDefaults.standard.set(raw, forKey: "licenseToken")
        return t
    }

    /// "<payload>.<signature>", both base64url; payload is JSON.
    nonisolated static func verify(_ raw: String) -> Token? {
        let parts = raw.split(separator: ".").map(String.init)
        guard parts.count == 2, let body = b64url(parts[0]), let sig = b64url(parts[1]),
              publicKey.isValidSignature(sig, for: body) else { return nil }
        return try? JSONDecoder().decode(Token.self, from: body)
    }

    nonisolated static func b64url(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }

    /// Hash of the Mac's hardware id: the same on every reinstall, says nothing about the owner.
    nonisolated static let macID: String = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let uuid = (IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String) ?? Support.installID
        return SHA256.hash(data: Data(("citac-licne-karte:" + uuid).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }()
}

// MARK: - Screens

/// Shown instead of a paid screen once the trial is over.
struct LockedView: View {
    let feature: License.Feature
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var license = License.shared
    var body: some View {
        if license.token == nil {
            // Never reached the server: the trial is there, it only needs one check
            Prompt(symbol: "wifi.exclamationmark", tint: Color.brand, title: feature.title,
                   text: "Proba od 30 dana sa svim funkcijama počinje čim se aplikacija jednom poveže na internet. Proverite vezu i kliknite „Proveri ponovo“.",
                   action: ("Proveri ponovo", { Task { await License.shared.refresh(force: true) } }),
                   secondary: ("Unesi licencni ključ", { monitor.route = .license }))
        } else {
        Prompt(symbol: "lock", tint: Color.brand, title: feature.title,
               text: "Probni period je istekao. Ova funkcija je u paketu \(feature.package.title). Čitanje, štampa i PDF ostaju besplatni.",
               action: ("Unesi licencni ključ", { monitor.route = .license }),
               secondary: ("Pogledaj pakete", { NSWorkspace.shared.open(License.packagesURL) }))
        }
    }
}

extension View {
    /// The screen itself while the trial or a package allows it, otherwise the lock.
    @ViewBuilder func requires(_ f: License.Feature) -> some View {
        if License.shared.allows(f) { self } else { LockedView(feature: f) }
    }
}

struct LicenseView: View {
    @ObservedObject private var license = License.shared
    @State private var key = ""
    @State private var message: (String, Bool)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Licenca")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Čitanje kartica, prikaz, štampa, PDF i kopiranje su besplatni zauvek. Ostale funkcije rade 30 dana besplatno, a posle toga uz paket Lični ili Poslovni."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Panel {
                    HStack(spacing: 12) {
                        Image(systemName: license.package != nil ? "checkmark.seal.fill" : license.inTrial ? "clock" : "lock.open")
                            .font(.title2).foregroundStyle(license.package != nil ? Color.green : license.statusColor ?? Color.brand).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t(license.status)).font(.headline).foregroundStyle(license.statusColor ?? Color.primary)
                            Text(t(detail)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    .padding(14)
                }
                if license.package == nil {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(t("Licencni ključ")).font(.headline)
                        HStack(spacing: 8) {
                            TextField(t("XXXXX-XXXXX-XXXXX-XXXXX"), text: $key)
                                .textFieldStyle(.roundedBorder).font(.body.monospaced()).frame(maxWidth: 300)
                                .onSubmit { Task { await activate() } }
                                .help(t("Ključ iz emaila koji ste dobili posle kupovine. Svaki ključ važi za jedan računar."))
                            Button(t(license.busy ? "Aktiviram…" : "Aktiviraj")) { Task { await activate() } }
                                .buttonStyle(SoftButtonStyle(prominent: true)).disabled(key.count < 20 || license.busy)
                                .help(t("Proverava ključ na serveru i vezuje ga za ovaj računar."))
                        }
                        HStack(spacing: 8) {
                            Button(t("Pogledaj pakete i cene")) { NSWorkspace.shared.open(License.packagesURL) }
                                .buttonStyle(SoftButtonStyle()).help(t("Otvara stranicu sa opisom paketa Lični i Poslovni."))
                            pageButton
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Button(t(license.busy ? "Odjavljujem…" : "Odjavi ovaj računar")) { Task { await deactivate() } }
                            .buttonStyle(SoftButtonStyle()).disabled(license.busy)
                            .help(t("Oslobađa ključ, da biste ga aktivirali na drugom računaru. Ovaj računar posle toga radi kao besplatna verzija."))
                        Button(t("Proveri licencu")) { Task { await license.refresh(force: true) } }
                            .buttonStyle(SoftButtonStyle()).disabled(license.busy)
                            .help(t("Ponovo proverava licencu na serveru, na primer posle obnove pretplate."))
                        pageButton
                    }
                }
                if let (m, ok) = message {
                    Label(t(m), systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .orange).fixedSize(horizontal: false, vertical: true)
                }
                packages
                Text(t("Oznaka ovog Mac-a: \(License.macID.prefix(8)). Uz nju se šalju model Mac-a i verzije macOS-a i aplikacije, bez ličnih podataka, da jedan ključ važi za jedan računar i da proba traje 30 dana po Mac-u."))
                    .font(.caption).foregroundStyle(.tertiary).textSelection(.enabled)
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task { await license.refresh(force: true) }
    }

    private var pageButton: some View {
        Button(t("Moja licenca na internetu")) { NSWorkspace.shared.open(License.pageURL) }
            .buttonStyle(SoftButtonStyle())
            .help(t("Stranica sa paketom, rokom i računarom na kom je ključ. Tu se ključ oslobađa sa računara koji više ne koristite."))
    }

    private var detail: String {
        if license.package != nil, let u = license.validUntil {
            return "Ključ \(license.key ?? "") važi do \(ContractText.date(u)) Pretplata se obnavlja svake godine."
        }
        if license.inTrial { return "Sve funkcije su uključene do \(ContractText.date(Calendar.current.date(byAdding: .day, value: license.trialDaysLeft, to: Date())!)) Posle toga ostaje besplatna verzija, bez gubitka podataka." }
        if license.token == nil { return "Proba od 30 dana počinje čim se aplikacija jednom poveže na internet. Do tada rade čitanje, prikaz, štampa, PDF i kopiranje." }
        return "Rade čitanje, prikaz, štampa, PDF i kopiranje. Za ostale funkcije unesite ključ."
    }

    private var packages: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("Šta je u kom paketu")).font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
                row("Čitanje, prikaz, štampa, PDF, kopiranje", "Besplatno")
                Divider()
                ForEach([License.Feature.sign, .verify, .contracts, .pin, .reminder, .ePorezi], id: \.title) { f in row(f.title, "Lični") }
                Divider()
                ForEach([License.Feature.batchSign, .guest, .autoPrint, .history, .export, .forms, .autoType, .members, .vehicles], id: \.title) { f in row(f.title, "Poslovni") }
            }
            .font(.callout)
            Text(t("Lični: 1.990 din godišnje, jedan računar. Poslovni: 5.990 din godišnje po računaru, sa popustom od 10% za 3 računara, 20% za 5 i 30% za 10 i više."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ a: String, _ b: String) -> some View {
        GridRow {
            Text(t(a))
            Text(t(b)).foregroundStyle(.secondary)
        }
    }

    private func activate() async {
        message = nil
        do { try await License.shared.activate(key); message = ("Ključ je aktiviran na ovom računaru.", true); key = "" }
        catch { message = (error.localizedDescription, false) }
    }

    private func deactivate() async {
        message = nil
        do { try await License.shared.deactivate(); message = ("Ovaj računar je odjavljen. Ključ možete aktivirati na drugom računaru.", true) }
        catch { message = (error.localizedDescription, false) }
    }
}
