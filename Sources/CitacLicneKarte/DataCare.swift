// Data care: backup and move of the registries, the processing log and the data processing
// statement (Podešavanja > Podaci).
import AppKit
import CommonCrypto
import CryptoKit
import SwiftUI

// MARK: - Processing log

/// What was done with whose card data, for the business that uses the app (ZZPL accountability).
/// No JMBG: first name and the surname's initial. Entries older than 12 months go at launch.
enum ProcessingLog {
    struct Entry: Codable, Equatable {
        var t: Date
        var action: String
        var doc: String
        var who: String
    }

    static var enabled = !CommandLine.arguments.contains("--demo") && !CommandLine.arguments.contains("--self-test")
    static var file: URL { HistoryStore.dir.appendingPathComponent("dnevnik-obrade.jsonl") }
    private static let lock = NSLock()

    static func who(_ doc: CardDocument) -> String {
        let initial = doc.surname.first.map { " \($0)." } ?? ""
        return (doc.givenName + initial).trimmingCharacters(in: .whitespaces)
    }

    static func add(_ action: String, _ doc: CardDocument? = nil, who: String? = nil, at now: Date = Date()) {
        guard enabled else { return }
        let e = Entry(t: now, action: action, doc: doc?.kind.rawValue ?? "", who: who ?? doc.map(Self.who) ?? "")
        guard var line = try? JSONEncoder.iso.encode(e) else { return }
        line.append(0x0A)
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: HistoryStore.dir, withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(line); try? h.close()
        } else {
            try? line.write(to: file)
        }
    }

    static func entries(_ url: URL? = nil) -> [Entry] {
        guard let data = try? Data(contentsOf: url ?? file) else { return [] }
        return data.split(separator: 0x0A).compactMap { try? JSONDecoder.iso.decode(Entry.self, from: Data($0)) }
    }

    /// Keeps the last 12 months (called at launch).
    static func prune(now: Date = Date()) {
        guard enabled else { return }
        let cutoff = Calendar.current.date(byAdding: .month, value: -12, to: now)!
        lock.lock(); defer { lock.unlock() }
        let all = entries(), keep = all.filter { $0.t >= cutoff }
        guard keep.count < all.count else { return }
        let data = keep.compactMap { try? JSONEncoder.iso.encode($0) }.reduce(into: Data()) { $0 += $1; $0.append(0x0A) }
        try? data.write(to: file, options: .atomic)
    }

    static func csv(_ list: [Entry]) -> Data {
        CSV.table([["Vreme", "Radnja", "Dokument", "Osoba"]] + list.map { [CSV.time($0.t), $0.action, $0.doc, $0.who] })
    }
}

extension JSONEncoder {
    static let iso: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

// MARK: - Backup

/// One password-protected file with the registries: members (with photos), vehicles, visits, fees,
/// the processing log, the work order counter, remembered form fields and registration reminders.
/// Today's read list stays out: it is other people's data kept for one day only.
/// Format: "EISPRAVA-KOPIJA-1\n", 16-byte salt, AES-GCM (PBKDF2-SHA256, 200 000 rounds) of a JSON payload.
enum Backup {
    static let magic = Array("EISPRAVA-KOPIJA-1\n".utf8)
    static let fileType = "eisprava-kopija"
    static let rounds: UInt32 = 200_000
    static let defaultsKeys = ["workOrderLastNumber", "registrationUntil", "contractLastUsed", "contractPlace", "contractCurrency",
                               "autoTypeOrder", "autoTypeVehicleOrder", "signReason", "visibleSignature", "signTimestamp"]

    struct Payload: Codable {
        var format = 1
        var created = Date()
        var app = Repo.version
        var files: [String: Data] = [:]   // path inside the data folder -> bytes
        var defaults: Data?               // binary plist of the settings above
    }

    enum Failure: LocalizedError {
        case notBackup, wrongPassword, shortPassword
        var errorDescription: String? {
            switch self {
            case .notBackup: return "Ovo nije rezervna kopija aplikacije eIsprava."
            case .wrongPassword: return "Lozinka nije tačna ili je fajl oštećen."
            case .shortPassword: return "Lozinka mora imati bar 8 znakova."
            }
        }
    }

    static func key(_ password: String, salt: [UInt8]) -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        _ = pw.withUnsafeBufferPointer { p in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), UnsafeRawPointer(p.baseAddress!).assumingMemoryBound(to: Int8.self), pw.count,
                                 salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        }
        return SymmetricKey(data: out)
    }

    static func collect(from dir: URL, defaults: UserDefaults = .standard) -> Payload {
        var p = Payload()
        let fm = FileManager.default
        if let walker = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                let rel = String(url.standardizedFileURL.path.dropFirst(dir.standardizedFileURL.path.count + 1))
                guard !rel.hasPrefix("ocitano-"), let data = try? Data(contentsOf: url) else { continue }
                p.files[rel] = data
            }
        }
        var d: [String: Any] = [:]
        for k in defaultsKeys { if let v = defaults.object(forKey: k) { d[k] = v } }
        for (k, v) in defaults.dictionaryRepresentation() where k.hasPrefix("form.") { d[k] = v }
        p.defaults = try? PropertyListSerialization.data(fromPropertyList: d, format: .binary, options: 0)
        return p
    }

    static func seal(_ p: Payload, password: String) throws -> Data {
        guard password.count >= 8 else { throw Failure.shortPassword }
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt) == errSecSuccess else { throw Failure.notBackup }
        let body = try AES.GCM.seal(try JSONEncoder.iso.encode(p), using: key(password, salt: salt)).combined!
        return Data(magic + salt) + body
    }

    static func open(_ data: Data, password: String) throws -> Payload {
        let b = [UInt8](data)
        guard b.count > magic.count + 16 + 28, Array(b.prefix(magic.count)) == magic else { throw Failure.notBackup }
        let salt = Array(b[magic.count..<(magic.count + 16)])
        guard let box = try? AES.GCM.SealedBox(combined: Data(b[(magic.count + 16)...])),
              let json = try? AES.GCM.open(box, using: key(password, salt: salt)) else { throw Failure.wrongPassword }
        return try JSONDecoder.iso.decode(Payload.self, from: json)
    }

    /// Replaces the data folder with the backup. The current folder goes to the Trash first, never deleted.
    static func restore(_ p: Payload, into dir: URL, defaults: UserDefaults = .standard) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.path) { try fm.trashItem(at: dir, resultingItemURL: nil) }
        for (rel, data) in p.files {
            guard !rel.contains(".."), !rel.hasPrefix("/") else { continue }
            let url = dir.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
        if let raw = p.defaults, let d = try? PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any] {
            for (k, v) in d where defaultsKeys.contains(k) || k.hasPrefix("form.") { defaults.set(v, forKey: k) }
        }
    }

    // MARK: UI flow

    /// Asks for a password (twice when creating). Nil when cancelled.
    @MainActor static func askPassword(confirm: Bool) -> String? {
        let a = NSAlert()
        a.messageText = t(confirm ? "Lozinka za rezervnu kopiju" : "Lozinka rezervne kopije")
        a.informativeText = t(confirm ? "Bar 8 znakova. Bez lozinke kopija ne može da se otvori, ni nama ni vama. Zapišite je na sigurno mesto."
                                      : "Upišite lozinku koju ste izabrali kada ste pravili kopiju.")
        let first = NSSecureTextField(frame: NSRect(x: 0, y: confirm ? 30 : 0, width: 260, height: 24))
        let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        first.placeholderString = t("Lozinka"); second.placeholderString = t("Ponovite lozinku")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: confirm ? 54 : 24))
        box.addSubview(first); if confirm { box.addSubview(second) }
        a.accessoryView = box
        a.addButton(withTitle: t("U redu")); a.addButton(withTitle: t("Otkaži"))
        a.window.initialFirstResponder = first
        while a.runModal() == .alertFirstButtonReturn {
            let pw = first.stringValue
            if pw.count < 8 { a.informativeText = t("Lozinka mora imati bar 8 znakova."); continue }
            if confirm && pw != second.stringValue { a.informativeText = t("Lozinke se ne poklapaju."); continue }
            return pw
        }
        return nil
    }

    /// Returns a message for the user, nil when cancelled.
    @MainActor static func export() -> (String, Bool)? {
        guard let pw = askPassword(confirm: true) else { return nil }
        do {
            let data = try seal(collect(from: HistoryStore.dir), password: pw)
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            guard let url = Output.save(data, name: "eIsprava rezervna kopija \(f.string(from: Date()))", type: fileType) else { return nil }
            ProcessingLog.add("Napravljena rezervna kopija", who: url.lastPathComponent)
            return ("Kopija je sačuvana: \(url.lastPathComponent). Čuvajte je van ovog računara (USB, drugi disk).", true)
        } catch { return (error.localizedDescription, false) }
    }

    /// Restores and relaunches the app, so every screen reads the restored registries.
    @MainActor static func importBackup() -> (String, Bool)? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = []
        panel.allowsOtherFileTypes = true
        panel.message = t("Izaberite fajl rezervne kopije (.\(fileType)).")
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return nil }
        guard let pw = askPassword(confirm: false) else { return nil }
        do {
            let p = try open(data, password: pw)
            let confirm = NSAlert()
            confirm.messageText = t("Zameniti evidenciju na ovom računaru?")
            confirm.informativeText = t("Kopija od \(ContractText.date(p.created)) zamenjuje članove, vozila i dolaske na ovom računaru. Sadašnji podaci idu u Kantu, odakle mogu da se vrate. Aplikacija se zatim ponovo otvara.")
            confirm.addButton(withTitle: t("Zameni")); confirm.addButton(withTitle: t("Otkaži"))
            guard confirm.runModal() == .alertFirstButtonReturn else { return nil }
            try restore(p, into: HistoryStore.dir)
            ProcessingLog.add("Vraćena rezervna kopija", who: url.lastPathComponent)
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; open " + Admin.shellQuote(Bundle.main.bundlePath)]
            try? relaunch.run()
            NSApp.terminate(nil)
            return nil
        } catch { return (error.localizedDescription, false) }
    }
}

// MARK: - Statement

enum ProcessingStatement {
    static let text = """
    Izjava o obradi podataka o ličnosti u aplikaciji eIsprava

    1. Rukovalac podacima je firma ili lice koje koristi aplikaciju. eIsprava je program na računaru rukovaoca i ne obrađuje podatke za svoj račun.
    2. Podaci se čitaju sa lične karte, zdravstvene knjižice ili saobraćajne dozvole samo kada se kartica ubaci u čitač na ovom računaru.
    3. Podaci sa kartica ostaju na ovom računaru. Aplikacija ih ne šalje na internet. Serveru licence ide samo anonimna oznaka računara, model računara i verzija programa. Tehnički izveštaj o čitaču ne sadrži podatke sa kartice.
    4. Lista očitanih se briše na kraju dana. Evidencija članova i vozila se čuva dok je rukovalac ne obriše. JMBG se u evidenciji članova ne čuva: član se prepoznaje po jednosmernom otisku iz kog se JMBG ne može izračunati.
    5. Dnevnik obrade beleži vreme, radnju, vrstu dokumenta, ime i početno slovo prezimena. Zapisi stariji od 12 meseci se brišu sami.
    6. Ugovori, obrasci i PDF dokumenti se čuvaju samo tamo gde ih rukovalac sačuva. Rok čuvanja određuje rukovalac, u skladu sa propisima koji se na njega odnose.
    7. Rezervna kopija evidencije je šifrovana lozinkom koju zna samo rukovalac.
    8. Lice čiji se podaci obrađuju prava iz Zakona o zaštiti podataka o ličnosti ostvaruje kod rukovaoca.
    """
}

// MARK: - Settings tab

struct DataSettingsView: View {
    @State private var message: (String, Bool)?
    @State private var logCount = ProcessingLog.entries().count
    @State private var showStatement = false

    var body: some View {
        Form {
            Section {
                Button(t("Napravi rezervnu kopiju…")) { message = Backup.export() ?? message }
                    .help(t("Članovi sa slikama, vozila, dolasci, članarine, brojač radnih naloga, zapamćena polja obrazaca i podsetnici za registraciju, u jednom fajlu sa lozinkom."))
                Button(t("Vrati iz rezervne kopije…")) { message = Backup.importBackup() ?? message }
                    .help(t("Zamenjuje evidenciju na ovom računaru podacima iz kopije. Sadašnji podaci idu u Kantu."))
                if let m = message {
                    Text(t(m.0)).font(.caption).foregroundStyle(m.1 ? Color.green : Color.orange).fixedSize(horizontal: false, vertical: true)
                }
            } header: { Text(t("Rezervna kopija i prenos na drugi računar")) } footer: {
                Text(t("Evidencija postoji samo na ovom računaru. Napravite kopiju posle svakog većeg unosa i čuvajte je van računara."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                LabeledContent(t("Zapisa u dnevniku"), value: "\(logCount)")
                Button(t("Izvezi dnevnik (Excel)…")) {
                    Output.save(ProcessingLog.csv(ProcessingLog.entries()), name: "eIsprava dnevnik obrade", type: "csv")
                }
                .disabled(logCount == 0)
                .help(t("Tabela svih zapisa za poslednjih 12 meseci, za inspekciju ili internu kontrolu."))
            } header: { Text(t("Dnevnik obrade podataka")) } footer: {
                Text(t("Beleži očitavanje, štampu, čuvanje fajlova i promene u evidenciji: vreme, radnju, vrstu dokumenta, ime i početno slovo prezimena. JMBG se ne beleži."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                DisclosureGroup(t("Prikaži izjavu"), isExpanded: $showStatement) {
                    Text(t(ProcessingStatement.text)).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Button(t("Kopiraj izjavu")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(t(ProcessingStatement.text), forType: .string)
                }
                .help(t("Tekst za vašu politiku privatnosti, oglasnu tablu ili inspekciju."))
            } header: { Text(t("Izjava o obradi podataka")) }
        }
        .formStyle(.grouped)
        .onAppear { logCount = ProcessingLog.entries().count }
    }
}
