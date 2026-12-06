import SwiftUI
import CryptoKit
import CryptoTokenKit
import PDFKit

@main
struct CitacApp: App {
    @StateObject private var monitor = CardMonitor(demo: CommandLine.arguments.contains("--demo"))
    @StateObject private var updater = Updater()
    @AppStorage(Script.key) private var cyrillic = true

    init() {
        // Cyrillic is the default script; the qualified certificate is published unless turned off
        UserDefaults.standard.register(defaults: [Script.key: true, DriverSettings.key: true])
        if CommandLine.arguments.contains("--self-test") { SelfTest.run() }
        if CommandLine.arguments.contains("--probe") { Probe.run() }
        // --dump [--full] | --dump-replay file | --dump-anon in out: card snapshot for later development
        if CommandLine.arguments.contains("--dump") { Dump.run(full: CommandLine.arguments.contains("--full")) }
        if let i = CommandLine.arguments.firstIndex(of: "--dump-replay"), i + 1 < CommandLine.arguments.count { Dump.replay(CommandLine.arguments[i + 1]) }
        if let i = CommandLine.arguments.firstIndex(of: "--dump-anon"), i + 2 < CommandLine.arguments.count { Dump.anonymizeFile(CommandLine.arguments[i + 1], CommandLine.arguments[i + 2]) }
        if let i = CommandLine.arguments.firstIndex(of: "--sign-pdf-with-key"), i + 5 < CommandLine.arguments.count { SignCLI.run(Array(CommandLine.arguments[(i + 1)...])) }
        if let i = CommandLine.arguments.firstIndex(of: "--verify-pdf"), i + 1 < CommandLine.arguments.count { VerifyCLI.run(Array(CommandLine.arguments[(i + 1)...])) }
        // --xmlsign-test in.xml out.xml key-pkcs1.der cert.der: ePorezi XML signature with a software key
        if let i = CommandLine.arguments.firstIndex(of: "--xmlsign-test"), i + 4 < CommandLine.arguments.count {
            let a = Array(CommandLine.arguments[(i + 1)...])
            let sem = DispatchSemaphore(value: 0)
            Task.detached {
                do {
                    let fm = FileManager.default
                    guard let xml = fm.contents(atPath: a[0]), let key = fm.contents(atPath: a[2]), let cert = fm.contents(atPath: a[3]) else { print("cannot read inputs"); exit(1) }
                    let out = try await XMLDSig.sign(xml, certificate: cert, rawSign: SignCLI.softwareSigner(key))
                    try out.write(to: URL(fileURLWithPath: a[1]))
                    print("signed:", a[1]); exit(0)
                } catch { print("ERROR:", error.localizedDescription); exit(1) }
            }
            sem.wait()
        }
        // --license-cli stanje|aktiviraj|odjavi [KEY]: the license calls the Licenca screen makes, for testing
        if let i = CommandLine.arguments.firstIndex(of: "--license-cli"), i + 1 < CommandLine.arguments.count {
            let a = Array(CommandLine.arguments[(i + 1)...])
            Task { @MainActor in
                let l = License.shared
                do {
                    switch a[0] {
                    case "aktiviraj": try await l.activate(a[1])
                    case "odjavi": try await l.deactivate()
                    default: await l.refresh(force: true)
                    }
                } catch { print("ERROR:", error.localizedDescription) }
                print("mac:", License.macID, "| status:", l.status, "| package:", l.package?.rawValue ?? "-", "| key:", l.key ?? "-",
                      "| until:", l.validUntil.map { "\($0)" } ?? "-", "| trial days left:", l.trialDaysLeft,
                      "| guest allowed:", l.allows(.guest), "| sign allowed:", l.allows(.sign))
                exit(0)
            }
            RunLoop.main.run()
        }
        // --diagnostics: prints the reader part of a report (what "Pošalji izveštaj" attaches besides card answers)
        if CommandLine.arguments.contains("--diagnostics") {
            print(Support.macModel); print(CardMonitor.systemReaders()); print(CardMonitor.usbReaders()); exit(0)
        }
        // --contract-pdf <path>: writes a demo lease contract, for checking the layout
        if let i = CommandLine.arguments.firstIndex(of: "--contract-pdf"), i + 1 < CommandLine.arguments.count,
           let a = CardMonitor(demo: true).current {
            let d = ContractDraft()
            d.start(ContractTemplate.flatLease)
            d.take(a)
            d.take(CardDocument(kind: .id, givenName: "Марија", surname: "Марић", personalNumber: "0202992715001", photo: nil, expiry: "", groups: a.groups))
            d.values = ["address": "Beograd, Krunska 12, stan 7", "flat": "dvosoban stan, 54 m²", "rent": "600", "deposit": "600"]
            try? d.pdf().write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        // --pdf <path>: writes the demo ID printout, for checking the layout
        if let i = CommandLine.arguments.firstIndex(of: "--pdf"), i + 1 < CommandLine.arguments.count,
           let doc = CardMonitor(demo: true).current {
            try? Output.pdf(doc, cyrillic: Script.isCyrillic).write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            exit(0)
        }
        NSApplication.shared.setActivationPolicy(.regular)
        MainActor.assumeIsolated { Appearance.apply() }
        TokenDriverRegistration.register()
        DriverSettings.setPublishSigning(UserDefaults.standard.bool(forKey: DriverSettings.key))
        if !CommandLine.arguments.contains("--demo") { CardWatcherAgent.apply(); LegacyApp.cleanUp() }
        ProcessingLog.prune()
    }

    var body: some Scene {
        Window("eIsprava", id: "main") {
            RootView()
                .id(cyrillic)   // one setting re-renders every screen in the chosen script
                .environmentObject(monitor)
                .environmentObject(updater)
                .frame(minWidth: 820, minHeight: 560)
                .background(WindowMemory())
        }
        .defaultSize(width: 980, height: 680)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(t("O aplikaciji") + " eIsprava") { About.show() }
                Button(t("Proveri ažuriranja…")) { Task { await updater.check(manual: true) } }
            }
            CommandGroup(after: .appSettings) {
                Button(t("Licenca…")) { monitor.route = .license }
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .importExport) {
                Button(t("Izvezi očitane u Excel (CSV)…")) {
                    Output.save(CSV.make(monitor.history), name: "ocitani-dokumenti", type: "csv")
                }
                .keyboardShortcut("e")
                .disabled(monitor.history.isEmpty || !License.shared.allows(.export))
            }
        }
        Settings {
            SettingsView().environmentObject(monitor)
        }
    }
}

enum About {
    static func show() {
        let credits = NSAttributedString(string: """
        Čita ličnu kartu i zdravstvenu knjižicu sa čipom, štampa ih i podešava Firefox za prijavu na eUpravu.
        Podaci ostaju na ovom Mac-u i ne šalju se nigde.

        Protokol kartica preuzet iz projekta Baš Čelik, © Nikola Ubavić, MIT licenca.
        Modul za prijavu: srb-id-pkcs11, Nikola Ubavić, javno dobro (public domain).
        Aplikacija nije zvanični softver MUP-a ni RFZO-a.

        github.com/\(Repo.slug)
        """, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .applicationName: "eIsprava"])
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Self-test (--self-test): a virtual card answers APDUs from synthetic files.

final class VirtualCard: CardIO {
    let atr: [UInt8]
    let files: [[UInt8]: [UInt8]]   // file id -> content with header
    let apps: Set<[UInt8]>
    private var selected: [UInt8]?
    // Signing simulation: PIN, tries counter, raw RSA with a software key
    var pin = "1234", tries = 3, pinSent = 0
    var rawRSA: (([UInt8]) -> [UInt8])?
    init(atr: [UInt8], files: [[UInt8]: [UInt8]], apps: Set<[UInt8]>) { self.atr = atr; self.files = files; self.apps = apps }

    func transmit(_ a: [UInt8]) async throws -> [UInt8] {
        switch (a[1], a[2]) {
        case (0xA4, 0x04):
            return apps.contains(Array(a[5..<5 + Int(a[4])])) ? [0x90, 0x00] : [0x6A, 0x82]
        case (0xA4, let p1):
            let id = Array(a[5..<5 + Int(a[4])])
            guard let f = files[id] else { return [0x6A, 0x82] }
            selected = id
            // PKCS#15 applet selects (P1 00) answer with an FCI carrying the file size
            return p1 == 0x00 ? [0x62, 0x04, UInt8(f.count >> 8), UInt8(f.count & 0xFF), 0x90, 0x00] : [0x90, 0x00]
        case (0x20, _):
            if a.count == 4 { return tries == 0 ? [0x69, 0x83] : [0x63, 0xC0 | UInt8(tries)] }   // counter only
            pinSent += 1
            guard tries > 0 else { return [0x69, 0x83] }
            if Array(a[5..<13]) == CardReader.padPIN(pin) { tries = 3; return [0x90, 0x00] }
            tries -= 1
            return [0x63, 0xC0 | UInt8(tries)]
        case (0x22, _):
            return [0x90, 0x00]
        case (0x2A, _):
            guard let rawRSA else { return [0x6D, 0x00] }
            return rawRSA([a[3]] + Array(a[5..<5 + Int(a[4])])) + [0x90, 0x00]
        case (0xB0, _):
            guard let s = selected, let f = files[s] else { return [0x69, 0x86] }
            let off = Int(a[2]) << 8 | Int(a[3]), le = a[4] == 0 ? 256 : Int(a[4])
            return Array(f[min(off, f.count)..<min(off + le, f.count)]) + [0x90, 0x00]
        default:
            return [0x6D, 0x00]
        }
    }
}

enum SelfTest {
    static func rec(_ tag: Int, _ v: [UInt8]) -> [UInt8] { [UInt8(tag & 0xFF), UInt8(tag >> 8), UInt8(v.count & 0xFF), UInt8(v.count >> 8)] + v }
    static func s(_ tag: Int, _ v: String) -> [UInt8] { rec(tag, Array(v.utf8)) }
    static func u(_ tag: Int, _ v: String) -> [UInt8] { rec(tag, [0xFF, 0xFE] + Array(v.data(using: .utf16LittleEndian)!)) }
    static func file(_ body: [UInt8], header: Int = 4) -> [UInt8] {
        [UInt8](repeating: 0, count: header - 2) + [UInt8(body.count & 0xFF), UInt8(body.count >> 8)] + body
    }

    // Self-signed test certificates (EC P-256, valid until 01.01.2030), one with digitalSignature, one with nonRepudiation.
    static let loginCertB64 = "MIIBoTCCAUagAwIBAgIUGzMisOSvZingzirwv4wGw9crM3AwCgYIKoZIzj0EAwIwLjEdMBsGA1UEAwwUUGV0YXIgUGV0cm92aWMgbG9naW4xDTALBgNVBAoMBFRlc3QwHhcNMjUwMTAxMDAwMDAwWhcNMzAwMTAxMDAwMDAwWjAuMR0wGwYDVQQDDBRQZXRhciBQZXRyb3ZpYyBsb2dpbjENMAsGA1UECgwEVGVzdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABBwmkBP2ohUlWcKlEAkz3i/wNyW8R/zMHWwzlTKez+ZK5cAqHkGOrHX3nTyYdHuvj6n8ZgLwSaBmM2LixVafI9KjQjBAMB0GA1UdDgQWBBRBvH9Pqtwz40Xeb2bBegPoTUUwCTAPBgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIHgDAKBggqhkjOPQQDAgNJADBGAiEAmcfYp4eFFJIyUzQkkGiBjuGM4CiLmovnXsOD9JAeQ0ICIQCO7swK9AIExmbhRK8w4FJEu7umF8yDXz8rvIotCA84TA=="
    static let signCertB64 = "MIIBnjCCAUSgAwIBAgIUCG9/gc4lp1RuDk8SwAw/6oTOKSQwCgYIKoZIzj0EAwIwLTEcMBoGA1UEAwwTUGV0YXIgUGV0cm92aWMgc2lnbjENMAsGA1UECgwEVGVzdDAeFw0yNTAxMDEwMDAwMDBaFw0zMDAxMDEwMDAwMDBaMC0xHDAaBgNVBAMME1BldGFyIFBldHJvdmljIHNpZ24xDTALBgNVBAoMBFRlc3QwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAAQsjCUMIPNYvHPbyOsOwCKsuGn52hA7QXc+H8B5RWhFIBW+OxRKKOpZOehh3wzOLzAJx0Yc5F3u8YN+IeYzwuMLo0IwQDAdBgNVHQ4EFgQUXGsMP3sCLH7FFdRP5fgmCKZQGmIwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCBkAwCgYIKoZIzj0EAwIDSAAwRQIgMjynja9xibRWFSy1X8b6skEbX6EzJ4UOz+KXxYAqgUUCIQDVuQEwUJa3hiOiHSazEWwjfM23Y3605cbUhFSNVwlGDA=="

    /// Card certificate file: 6-byte header, 2-byte zlib header, raw deflate (Apple's .zlib).
    static func cardCert(_ b64: String) -> [UInt8] {
        let der = Data(base64Encoded: b64)!
        return [UInt8](repeating: 0, count: 6) + [0x78, 0x9C] + [UInt8](try! (der as NSData).compressed(using: .zlib) as Data)
    }

    /// Checks that need the main thread (AppKit text system, views' data), run before the async part.
    @MainActor static func mainThreadChecks() {
        var bad: [String] = []
        func ok(_ c: Bool, _ w: String) { if !c { bad.append(w) } }
        // Text documents to PDF (Word via the macOS text system, plain text)
        let tmp = FileManager.default.temporaryDirectory
        let long = (1...150).map { "Red \($0): Šećer, čokolada, đak, žaba. Ћирилица." }.joined(separator: "\n")
        let docx = tmp.appendingPathComponent("citac-selftest.docx"), txt = tmp.appendingPathComponent("citac-selftest.txt")
        let attr = NSAttributedString(string: long)
        try? attr.data(from: NSRange(location: 0, length: attr.length),
                       documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: docx)
        try? long.write(to: txt, atomically: true, encoding: .utf8)
        for u in [docx, txt] {
            let pdf = (try? Output.pdf(fromDocument: u)).flatMap { PDFDocument(data: $0) }
            ok(pdf.map { $0.pageCount >= 2 && ($0.string ?? "").contains("Šećer") } ?? false, "text to PDF: \(u.pathExtension)")
            try? FileManager.default.removeItem(at: u)
        }
        // Amounts in words
        ok(ContractText.words(2500) == "dve hiljade petsto", "words 2500: \(ContractText.words(2500))")
        ok(ContractText.words(21_001) == "dvadeset jedna hiljada jedan", "words 21001: \(ContractText.words(21_001))")
        ok(ContractText.words(1_250_000) == "jedan milion dvesta pedeset hiljada", "words 1250000")
        ok(ContractText.words(12_000) == "dvanaest hiljada" && ContractText.words(1000) == "hiljadu", "words 12000/1000")
        ok(ContractText.amount(5000, currency: "EUR") == "5.000 EUR (slovima: pet hiljada evra)", "amount: \(ContractText.amount(5000, currency: "EUR"))")
        ok(ContractText.amount(21, currency: "RSD") == "21 dinara (slovima: dvadeset jedan dinar)", "amount RSD")
        ok(ContractText.amount(1500, currency: "USD") == "1.500 USD (slovima: hiljadu petsto američkih dolara)"
           && ContractText.amount(22, currency: "USD").hasSuffix("dvadeset dva američka dolara)"), "amount USD")
        // eTurista order and formats
        let demo = CardMonitor(demo: true)
        guard let a = demo.current else { print("FAIL: demo card"); exit(1) }
        let g = GuestData.items(a)
        ok(g.first?.value == a.givenName && g.contains { $0.label == "Mesto prebivališta" && $0.value == "BEOGRAD" }
           && g.contains { $0.label == "Datum rođenja" && $0.value == "01.01.1990" } && g.contains { $0.label == "Pol" && $0.value == "Muški" },
           "guest items: \(g.map { "\($0.label)=\($0.value)" })")
        // Contract: same card twice is refused, two people fill both parties, text has the amount in words
        let draft = ContractDraft()
        draft.start(ContractTemplate.loan)
        draft.take(a); draft.take(a)
        ok(draft.parties.count == 1 && draft.notice != nil, "contract: same card twice")
        draft.take(CardDocument(kind: .id, givenName: "Марија", surname: "Марић", personalNumber: "0202992715001",
                                photo: nil, expiry: "01.01.2031.", groups: a.groups))
        draft.values["amount"] = "2000"
        let text = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
        ok(draft.parties.count == 2 && text.contains("UGOVOR O ZAJMU") && text.contains("dve hiljade evra") && text.contains("Marija"),
           "contract PDF: \(text.prefix(120))")
        ok(!draft.loanNeedsNotary && text.contains("primio u celosti"), "small loan in cash")
        draft.values["amount"] = "12000"
        let big = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
        ok(draft.loanNeedsNotary && big.contains("tekući račun"), "loan of 10.000 EUR or more goes through a bank account")
        // Every template renders with two people, and the last used one comes first
        let second = CardDocument(kind: .id, givenName: "Марија", surname: "Марић", personalNumber: "0202992715001",
                                  photo: nil, expiry: "01.01.2031.", groups: a.groups)
        let savedOrder = UserDefaults.standard.dictionary(forKey: "contractLastUsed")
        for tpl in ContractTemplate.all {
            draft.start(tpl); draft.take(a); draft.take(second)
            for i in tpl.inputs where i.kind != .date { draft.values[i.key] = i.kind == .amount ? "1500" : "Probni tekst" }
            let txt = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
            ok(txt.contains("Marija") && txt.contains("Petar") && !txt.contains("\\("), "template \(tpl.id)")
        }
        // Forms for firms: every one renders, choices keep their value, the clerk signs, the member form has no JMBG
        ok(ContractDraft.ordered(business: true).count == ContractTemplate.business.count
           && Set(ContractTemplate.business.map(\.id)).isDisjoint(with: ContractTemplate.all.map(\.id)), "business forms listed apart")
        for tpl in ContractTemplate.business {
            draft.start(tpl); draft.take(a); draft.take(second)
            for i in tpl.inputs where i.kind != .date {
                if case .choice = i.kind { continue }
                draft.values[i.key] = i.kind == .amount ? "1500" : "Probni tekst"
            }
            let txt = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
            let byCard = tpl.roles.contains { $0.kind == .person }
            ok((txt.contains("Petar") || !byCard) && !txt.contains("\\(") && (draft.missingInputs.isEmpty || !byCard), "form \(tpl.id): \(txt.prefix(160))")
            // CITAC_DUMP_FORMS=<folder>: writes each form as PDF, to look at the layout
            if let dir = ProcessInfo.processInfo.environment["CITAC_DUMP_FORMS"], let pdf = try? draft.pdf() {
                try? pdf.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(tpl.id).pdf"))
            }
        }
        // Member registry: new, then a visit, the same visit not twice, kept on disk without the JMBG
        let mdir = FileManager.default.temporaryDirectory.appendingPathComponent("citac-members-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: mdir) }
        let ms = MemberStore(dir: mdir), t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let r1 = ms.register(a, at: t0), r2 = ms.register(a, at: t0.addingTimeInterval(600)), r3 = ms.register(a, at: t0.addingTimeInterval(7200))
        ok(r1.1 == .new && r2.1 == .alreadyToday && r3.1 == .visit && ms.members.count == 1 && ms.members[0].visitCount == 2, "member visits")
        let reloaded = MemberStore(dir: mdir)
        let json = (try? String(contentsOf: mdir.appendingPathComponent("korisnici.json"), encoding: .utf8)) ?? ""
        ok(reloaded.members.first?.visitCount == 2 && reloaded.find(a) != nil && !json.contains(a.personalNumber), "members saved without JMBG")
        ok(Member.gender("M") == "Muški" && Member.gender("Ж") == "Ženski" && Member.gender("Muško") == "Muški", "member gender")
        ok(reloaded.members[0].matches("petrov beograd") && !reloaded.members[0].matches("marija"), "member search")
        reloaded.delete(reloaded.members[0])
        ok(MemberStore(dir: mdir).members.isEmpty, "member deleted")
        // Membership fee: paid 05.12. for a month runs through 04.01.; paying again continues from the old end
        let fs = MemberStore(dir: mdir), cal = Calendar.current
        let day = { (y: Int, mo: Int, d: Int) in cal.date(from: DateComponents(year: y, month: mo, day: d))! }
        fs.register(a, at: day(2026, 12, 5))
        let fid = fs.members[0].id
        fs.extend(fid, months: 1, today: day(2026, 12, 5))
        ok(fs.members[0].paidUntil == day(2027, 1, 4), "fee one month")
        fs.extend(fid, months: 1, today: day(2026, 12, 20))
        ok(fs.members[0].paidUntil == day(2027, 2, 4), "fee extended from old end")
        fs.extend(fid, months: 3, today: day(2027, 3, 1))
        ok(fs.members[0].paidUntil == day(2027, 5, 31), "fee after expiry starts today")
        ok(MemberStore(dir: mdir).members[0].paidUntil == day(2027, 5, 31), "fee saved")
        let csv = String(decoding: MemberStore.csv(fs.members), as: UTF8.self)
        ok(csv.hasPrefix("\u{FEFF}\"Ime\";") && csv.contains("31.05.2027.") && !csv.contains(a.personalNumber), "members CSV")
        ok(String(decoding: MemberStore.visitsCSV(fs.members), as: UTF8.self).components(separatedBy: "\r\n").count == 2, "visits CSV")
        fs.delete(fs.members[0])

        // Own Word template: marks split over runs, a diacritic mark, an unknown mark, escaping
        ok(WordTemplate.key("Datum rođenja") == "datum_rodjenja" && WordTemplate.key("Ime i prezime") == "ime_i_prezime", "word mark keys")
        var unknownMarks = Set<String>()
        let filled = WordTemplate.fill(xml: "<w:t>Ja, {{</w:t></w:r><w:r><w:t>ime}} {{Prezime}}, {{x}} {{jmbg}}</w:t>",
                                       values: ["ime": "Ana", "prezime": "A&B", "jmbg": "123"], unknown: &unknownMarks)
        ok(filled == "<w:t>Ja, Ana A&amp;B, {{x}} 123</w:t>" && unknownMarks == ["x"], "word fill: \(filled)")
        let wdir = FileManager.default.temporaryDirectory.appendingPathComponent("citac-wordtest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: wdir.appendingPathComponent("src/word"), withIntermediateDirectories: true)
        try? "<w:document><w:t>{{ime}} {{danas}}</w:t></w:document>".write(to: wdir.appendingPathComponent("src/word/document.xml"), atomically: true, encoding: .utf8)
        let zip = Process(); zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); zip.currentDirectoryURL = wdir.appendingPathComponent("src")
        zip.arguments = ["-q", "-r", wdir.appendingPathComponent("t.docx").path, "."]; try? zip.run(); zip.waitUntilExit()
        let outDocx = wdir.appendingPathComponent("out.docx")
        let marks = try? WordTemplate.make(template: wdir.appendingPathComponent("t.docx"), output: outDocx, values: WordTemplate.values(a))
        let unz = Process(), pipe = Pipe(); unz.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unz.arguments = ["-p", outDocx.path, "word/document.xml"]; unz.standardOutput = pipe; try? unz.run(); unz.waitUntilExit()
        let outXML = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ok(marks == [] && outXML.contains(a.givenName) && !outXML.contains("{{"), "word docx end to end")
        for c in [false, true] {
            let sample = wdir.appendingPathComponent("sample-\(c).docx"), out = wdir.appendingPathComponent("sample-out-\(c).docx")
            try? WordTemplate.writeSample(contract: c, to: sample)
            if let dir = ProcessInfo.processInfo.environment["CITAC_DUMP_FORMS"] {
                try? FileManager.default.copyItem(at: sample, to: URL(fileURLWithPath: dir).appendingPathComponent("primer-\(c ? "ugovor" : "izjava").docx"))
            }
            let left = try? WordTemplate.make(template: sample, output: out, values: WordTemplate.values(a))
            let u = Process(), pp = Pipe(); u.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            u.arguments = ["-p", out.path, "word/document.xml"]; u.standardOutput = pp; try? u.run(); u.waitUntilExit()
            let x = String(decoding: pp.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            ok(left == [] && x.contains(a.personalNumber) && !x.contains("{{") && (c ? x.contains("UGOVOR") : x.contains("IZJAVA")), "sample template \(c)")
        }
        ok(WordTemplate.keepingMarks("Ime {{ime}}") == "Ime {{ime}}", "marks kept")
        try? FileManager.default.removeItem(at: wdir)
        // Vehicle registry: new vehicle, a visit with km and work, kept by VIN, plate search ignores spaces, CSV without JMBG
        let car = CardDocument(kind: .vehicle, givenName: "BG123AB", surname: "ŠKODA OCTAVIA", personalNumber: "TMBJJ7NE0J0123456", photo: nil, expiry: "",
                               groups: [FieldGroup(title: "Vozilo", fields: [
                                   Field(label: "Registarska oznaka", value: "BG123AB"), Field(label: "Marka", value: "ŠKODA"), Field(label: "Model", value: "OCTAVIA"),
                                   Field(label: "Broj šasije", value: "TMBJJ7NE0J0123456"), Field(label: "Ime", value: "PETAR"),
                                   Field(label: "Prezime ili naziv", value: "PETROVIĆ"), Field(label: "JMBG / matični broj vlasnika", value: "0101990710020")])])
        let vdir = FileManager.default.temporaryDirectory.appendingPathComponent("citac-vehicles-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: vdir) }
        let vs = VehicleStore(dir: vdir)
        vs.register(car, at: t0, km: "84.250", work: "Mali servis")
        vs.register(car, at: t0.addingTimeInterval(86400 * 90), km: "91.000", work: "Gume")
        vs.update(car.personalNumber) { $0.phone = "0601234567" }
        let vr = VehicleStore(dir: vdir)
        ok(vr.vehicles.count == 1 && vr.find(car)?.visitCount == 2 && vr.find(car)?.lastKm == "91.000" && vr.find(car)?.owner == "PETAR PETROVIĆ"
           && vr.find(car)?.phone == "0601234567", "vehicle registry")
        ok(vr.vehicles[0].matches("bg 123-ab") && vr.vehicles[0].matches("škoda petrović") && !vr.vehicles[0].matches("fiat"), "vehicle search")
        let vcsv = String(decoding: VehicleStore.csv(vr.vehicles, registration: [car.personalNumber: t0]), as: UTF8.self)
        let vjson = (try? String(contentsOf: vdir.appendingPathComponent("vozila.json"), encoding: .utf8)) ?? ""
        ok(vcsv.contains("BG123AB") && vcsv.contains("91.000") && !vjson.contains("0101990710020") && !vcsv.contains("0101990710020"), "vehicle CSV without owner JMBG")
        ok(String(decoding: VehicleStore.visitsCSV(vr.vehicles), as: UTF8.self).components(separatedBy: "\r\n").count == 3, "vehicle visits CSV")
        vr.delete(vr.vehicles[0]); ok(VehicleStore(dir: vdir).vehicles.isEmpty, "vehicle deleted")
        // Registration reminder: days and wording
        let in10 = Calendar.current.date(byAdding: .day, value: 10, to: Date())!
        ok(RegistrationReminders.daysLeft(in10) == 10 && RegistrationReminders.status(in10).1 == .orange
           && RegistrationReminders.status(Date().addingTimeInterval(-86400 * 2)).0.hasPrefix("Registracija je istekla"), "registration status")
        // After a technical inspection: a year from the old expiry, or from today when it already passed
        let d20 = cal.date(byAdding: .day, value: 20, to: Date())!
        ok(cal.isDate(ReaderVehicle.renewed(d20), inSameDayAs: cal.date(byAdding: .year, value: 1, to: d20)!)
           && cal.isDate(ReaderVehicle.renewed(Date().addingTimeInterval(-86400 * 40)), inSameDayAs: cal.date(byAdding: .year, value: 1, to: Date())!)
           && cal.isDate(ReaderVehicle.renewed(nil), inSameDayAs: cal.date(byAdding: .year, value: 1, to: Date())!), "registration renewed after inspection")
        // A registry vehicle as a card: the same id, the owner and the plate for the work order; the reminder message
        let regCar = VehicleStore(dir: vdir).register(car, km: "1", work: "x")
        let asDoc = regCar.document
        ok(RegistrationReminders.id(asDoc) == regCar.id && asDoc.field("Vlasnik") == regCar.owner && asDoc.value("Registarska oznaka") == "BG123AB", "vehicle as a card")
        let sms = VehiclesView.reminderText(regCar, registrationUntil: t0, firm: "Servis Primer")
        ok(sms.contains("BG123AB") && sms.contains(ContractText.date(t0)) && sms.hasSuffix("Servis Primer")
           && VehiclesView.reminderText(regCar, registrationUntil: nil, firm: "").contains("servis"), "reminder message")
        ok(Contact.digits("+381 64/123-45 67") == "+381641234567", "phone digits")
        // Rent-a-car and handover with a vehicle card
        for tpl in [ContractTemplate.rentACar, ContractTemplate.vehicleHandover] {
            draft.start(tpl); draft.take(a); draft.take(second); draft.take(car)
            for i in tpl.inputs where i.kind != .date { if case .choice = i.kind { continue }; draft.values[i.key] = i.kind == .amount ? "150" : "Probni tekst" }
            let txt = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
            ok(txt.contains("TMBJJ7NE0J0123456") && txt.contains("Petar") && !txt.contains("\\("), "\(tpl.id) with vehicle: \(txt.prefix(200))")
            if let dir = ProcessInfo.processInfo.environment["CITAC_DUMP_FORMS"], let pdf = try? draft.pdf() {
                try? pdf.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(tpl.id)-vozilo.pdf"))
            }
        }
        // Work order: client from the card, the next number, labor and parts added up; the counter is put back
        let lastOrder = UserDefaults.standard.integer(forKey: ContractDraft.workOrderKey)
        draft.start(ContractTemplate.workOrder); draft.take(car)
        let orderNo = draft.values["number"] ?? ""
        draft.values["labor"] = "3000"; draft.values["partsPrice"] = "8500"; draft.values["complaint"] = "Mali servis"
        let order = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
        ok(orderNo == "\(lastOrder + 1)" && !(draft.values["client"] ?? "").isEmpty && order.contains("RADNI NALOG br. \(orderNo)")
           && order.contains("11.500 EUR") && order.contains("TMBJJ7NE0J0123456") && UserDefaults.standard.integer(forKey: ContractDraft.workOrderKey) == lastOrder + 1,
           "work order: \(order.prefix(300))")
        if let dir = ProcessInfo.processInfo.environment["CITAC_DUMP_FORMS"], let pdf = try? draft.pdf() {
            try? pdf.write(to: URL(fileURLWithPath: dir).appendingPathComponent("workorder-vozilo.pdf"))
        }
        UserDefaults.standard.set(lastOrder, forKey: ContractDraft.workOrderKey)
        // Typing into forms: chosen fields in order, dates without the trailing dot
        ok(AutoType.values(a, fields: ["Ime", "JMBG", "Datum rođenja", "LBO"]) == [a.givenName, a.personalNumber, "01.01.1990", ""],
           "auto type values: \(AutoType.values(a, fields: ["Ime", "JMBG", "Datum rođenja", "LBO"]))")
        // The face photo goes into the identification form
        let face = NSImage(size: NSSize(width: 60, height: 80), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
        let jpeg = face.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .jpeg, properties: [:]) }
        draft.start(ContractTemplate.aml)
        draft.take(CardDocument(kind: .id, givenName: a.givenName, surname: a.surname, personalNumber: a.personalNumber,
                                photo: jpeg, expiry: a.expiry, groups: a.groups))
        draft.values["firm"] = "Menjačnica Primer"; draft.values["staff"] = "Jovana Jović"
        let amlPDF = (try? draft.pdf()) ?? Data()
        ok(String(decoding: amlPDF, as: UTF8.self).contains("/Image") || amlPDF.range(of: Data("/Image".utf8)) != nil, "AML form has the photo")
        if let dir = ProcessInfo.processInfo.environment["CITAC_DUMP_FORMS"] { try? amlPDF.write(to: URL(fileURLWithPath: dir).appendingPathComponent("aml-photo.pdf")) }
        let aml = PDFDocument(data: amlPDF)?.string ?? ""
        ok(aml.contains(a.personalNumber) && aml.contains("Jovana Jović") && aml.contains("časova") && aml.contains("nije funkcioner"), "AML form: \(aml.prefix(300))")
        draft.start(ContractTemplate.membership); draft.take(a); draft.values["org"] = "Klub"
        let member = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
        ok(member.contains("Petar") && !member.contains(a.personalNumber), "member form without JMBG")
        // A company as a party: name, PIB and representative in the text and on the signature line
        draft.start(ContractTemplate.officeLease); draft.take(a); draft.take(second)
        for i in ContractTemplate.officeLease.inputs where i.kind != .date { draft.values[i.key] = i.kind == .amount ? "500" : "Probni tekst" }
        draft.companies["tenant"] = Company(name: "Primer d.o.o.", address: "Beograd, Krunska 1", pib: "100002887", mb: "07654321")
        ok(draft.missingInputs.isEmpty, "company filled")
        let firm = (try? draft.pdf()).flatMap { PDFDocument(data: $0)?.string } ?? ""
        ok(firm.contains("Primer d.o.o.") && firm.contains("100002887") && firm.contains("zastupa direktor Marija"),
           "company party: \(firm.prefix(400))")
        draft.companies["tenant"]?.name = ""
        ok(draft.missingInputs == ["Naziv firme"], "company name required")
        ok(Company.validPIB("100002887") && Company.validPIB("103920327") && !Company.validPIB("100002888") && !Company.validPIB("12345"), "PIB check")
        ok(!ContractTemplate.receipt.allowsCompany && ContractTemplate.vehicleSale.allowsCompany, "company only in two-party contracts")
        draft.start(ContractTemplate.gift)
        ok(ContractDraft.ordered(business: false).first?.id == "gift" && ContractDraft.ordered(business: false).count == ContractTemplate.all.count, "last used template first")
        UserDefaults.standard.set(savedOrder, forKey: "contractLastUsed")
        draft.start(ContractTemplate.vehicleSale)
        ok(draft.missingRole(ContractTemplate.vehicleSale)?.key == "seller", "vehicle contract first step")
        // License token: signed by the server, tampering is refused
        let tok = "eyJtYWMiOiIwMTIzNDU2Nzg5YWJjZGVmMDEyMzQ1Njc4OWFiY2RlZiIsInRyaWFsU3RhcnQiOjE3OTYyNTgwMzQsImlzc3VlZCI6MTc5NjI1ODAzNH0.T20cGWTPAQuTuBmjxlqVZjaK7GgZwy5vxMO2LPoDj74kUGGBw31_f_wQRB_9eccy9e58eVxrdLuDiGTf7iaJAg"
        ok(License.verify(tok)?.trialStart == 1796258034, "license token verifies")
        ok(License.verify("eyJtYWMiOiIxMTIz" + tok.dropFirst(16)) == nil, "tampered license token refused")
        ok(License.macID.count == 32 && License.macID == License.macID, "mac id stable")
        if !bad.isEmpty { bad.forEach { print("FAIL:", $0) }; print("SELF-TEST FAILED (\(bad.count))"); exit(1) }
    }

    static func run() {
        // Texts are checked in Latin whatever script this Mac uses; the argument domain is never saved
        UserDefaults.standard.setVolatileDomain([Script.key: false], forName: UserDefaults.argumentDomain)
        MainActor.assumeIsolated { mainThreadChecks() }
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            var failures = 0
            func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL:", what) } }

            // ID card, Gemalto layout (values invented)
            let id = VirtualCard(atr: [0x3B, 0x9E, 0x96, 0x80, 0x31, 0xFE, 0x45, 0x53, 0x43, 0x45, 0x20, 0x38, 0x2E, 0x30, 0x2D, 0x43, 0x32, 0x56, 0x30, 0x0D, 0x0A, 0x6C],
                files: [
                    [0x0F, 0x02]: file(s(1546, "012345678") + s(1547, "ID") + s(1549, "01012020") + s(1550, "01012030") + s(1551, "PU ZA GRAD BEOGRAD")),
                    [0x0F, 0x03]: file(s(1558, "0101990710020") + s(1559, "Петровић") + s(1560, "Петар") + s(1561, "Марко") + s(1562, "M")
                                       + s(1563, "BEOGRAD") + s(1564, "SAVSKI VENAC") + s(1565, "SRBIJA") + s(1566, "01011990")),
                    [0x0F, 0x04]: file(s(1569, "VRAČAR") + s(1570, "BEOGRAD") + s(1571, "KRUNSKA") + s(1572, "12") + s(1575, "3") + s(1578, "7") + s(1580, "15032021")),
                    [0x0F, 0x06]: file([0, 0, 0, 0, 0xFF, 0xD8, 0xFF, 0xD9]),
                    // PKCS#15: index 8FFF lists meta files 6001 (signing cert) and 6002 (login cert)
                    [0x8F, 0xFF]: [0x02, 0x00, 0x01, 0x60, 0x02, 0x60],
                    [0x60, 0x01]: [0x01, 0x71, 0x03, 0x00],
                    [0x60, 0x02]: [0x01, 0x71, 0x02, 0x00],
                    [0x71, 0x03]: cardCert(signCertB64),
                    [0x71, 0x02]: cardCert(loginCertB64),
                ],
                apps: [[0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x49, 0x44, 0x01],
                       [0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35]])
            do {
                let d = try await CardReader(io: id).read()
                let f = Dictionary(d.groups.flatMap(\.fields).map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
                check(d.kind == .id, "id kind")
                check(d.fullName == "Петар Петровић", "id name \(d.fullName)")
                check(f["JMBG"] == "0101990710020", "id jmbg")
                check(f["Datum rođenja"] == "01.01.1990.", "id birth date")
                check(f["Prebivalište i adresa stana"] == "BEOGRAD, VRAČAR, KRUNSKA 12/3/7", "id address \(f["Prebivalište i adresa stana"] ?? "")")
                check(f["Mesto rođenja, opština i država"] == "BEOGRAD, SAVSKI VENAC, SRBIJA", "id birth place")
                check(d.photo == Data([0xFF, 0xD8, 0xFF, 0xD9]), "id photo")
                check(d.expiry == "01.01.2030.", "id expiry")
                check(d.matches("petrovic") && d.matches("0101990") && d.matches("krunska") && !d.matches("jovanovic"), "search")
                let back = try JSONDecoder().decode(CardDocument.self, from: JSONEncoder().encode(d))
                check(back == d && back.photo == d.photo, "history codable roundtrip")

                var withCerts = d
                withCerts.certificates = try await CardReader(io: id).certificates()
                check(withCerts.certificates?.count == 2, "certificates read: \(withCerts.certificates?.count ?? -1)")
                check(withCerts.loginCertificate?.subject == "Petar Petrovic login", "login certificate \(withCerts.loginCertificate?.subject ?? "nil")")
                check(withCerts.certificates?.first?.signingOnly == true, "signing certificate detected")
                check(withCerts.loginCertificate?.expiryText == "01.01.2030.", "certificate expiry \(withCerts.loginCertificate?.expiryText ?? "")")
                check(try await CardReader(io: id).pinTriesLeft() == 3, "pin counter")
                let back2 = try JSONDecoder().decode(CardDocument.self, from: JSONEncoder().encode(withCerts))
                check(back2 == withCerts, "certificates codable roundtrip")
                // History files written before certificates existed still load
                let old = try JSONSerialization.data(withJSONObject: ["kind": "Lična karta", "readAt": 0, "givenName": "A", "surname": "B",
                                                                     "personalNumber": "1", "expiry": "", "groups": [], "id": UUID().uuidString])
                check((try? JSONDecoder().decode(CardDocument.self, from: old))?.certificates == nil, "old history decodes")
            } catch { check(false, "id read: \(error)") }

            // Medical card (values invented)
            let med = VirtualCard(atr: [0x3B, 0xF4, 0x13, 0x00, 0x00, 0x81, 0x31, 0xFE, 0x45, 0x52, 0x46, 0x5A, 0x4F, 0xED],
                files: [
                    [0x0D, 0x01]: file(u(1553, "Републички фонд за здравствено осигурање") + s(1555, "12345678901") + s(1557, "01012020") + s(1558, "01012030")),
                    [0x0D, 0x02]: file(s(1569, "11122233344") + u(1570, "Перић") + u(1571, "Perić") + u(1572, "Петар") + s(1574, "02031980")),
                    [0x0D, 0x03]: file(s(1586, "31122026")),
                    [0x0D, 0x04]: file(u(1601, "Марко") + s(1603, "01") + s(1604, "0203980710011") + u(1605, "Кнеза Милоша") + u(1610, "5") + u(1608, "Београд")),
                ],
                apps: [[0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x56, 0x53, 0x5A, 0x4B, 0x01]])
            do {
                let d = try await CardReader(io: med).read()
                let f = Dictionary(d.groups.flatMap(\.fields).map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
                check(d.kind == .medical, "med kind")
                check(d.fullName == "Петар Перић", "med name \(d.fullName)")
                check(f["LBO"] == "11122233344", "med lbo")
                check(f["Pol"] == "Muško", "med gender")
                check(f["Ulica i broj"] == "Кнеза Милоша 5", "med street")
                check(f["Overena do (upisano na kartici)"] == "31.12.2026.", "med valid until")
            } catch { check(false, "med read: \(error)") }

            // Vehicle registration card, BER layout (values invented)
            func ber(_ tag: [UInt8], _ v: [UInt8]) -> [UInt8] { tag + (v.count < 0x80 ? [UInt8(v.count)] : [0x81, UInt8(v.count)]) + v }
            func txt(_ tag: [UInt8], _ v: String) -> [UInt8] { ber(tag, Array(v.utf8)) }
            func vfile(_ body: [UInt8]) -> [UInt8] { [0x00, 0x00] + body }
            let veh = VirtualCard(atr: [0x3B, 0x9D, 0x13, 0x81, 0x31, 0x60, 0x37, 0x80, 0x31, 0xC0, 0x69, 0x4D, 0x54, 0x43, 0x4F, 0x53, 0x73, 0x02, 0x02, 0x04, 0x40],
                files: [
                    [0xD0, 0x01]: vfile(ber([0x71], txt([0x81], "BG123AB") + txt([0x8D], "20300115") + txt([0x8A], "TMBJJ7NE0J0123456")
                        + ber([0xA3], txt([0x87], "ŠKODA") + txt([0x89], "OCTAVIA"))
                        + ber([0xA1], ber([0xA2], txt([0x83], "PETROVIĆ") + txt([0x84], "PETAR") + txt([0x85], "BEOGRAD, KRUNSKA 12"))))),
                    [0xD0, 0x11]: vfile(ber([0x72], txt([0xC5], "2018") + txt([0x98], "M1") + txt([0xC2], "0101990710020"))),
                    [0xD0, 0x21]: vfile(ber([0x71], ber([0xA5], txt([0x90], "1598") + txt([0x91], "85")))),
                    [0xD0, 0x31]: vfile(ber([0x72], txt([0x9F, 0x24], "BELA"))),
                ],
                apps: [[0xA0, 0x00, 0x00, 0x01, 0x51, 0x00, 0x00]])
            do {
                let d = try await CardReader(io: veh).read()
                let f = Dictionary(d.groups.flatMap(\.fields).map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
                check(d.kind == .vehicle, "vehicle kind")
                check(f["Registarska oznaka"] == "BG123AB", "vehicle reg")
                check(f["Važi do"] == "15.01.2030.", "vehicle expiry \(f["Važi do"] ?? "")")
                check(f["Marka"] == "ŠKODA" && f["Model"] == "OCTAVIA", "vehicle make/model")
                check(f["Prezime ili naziv"] == "PETROVIĆ" && f["Adresa"] == "BEOGRAD, KRUNSKA 12", "vehicle owner")
                check(f["Zapremina motora (cm³)"] == "1598" && f["Snaga motora (kW)"] == "85", "vehicle engine (merged 71)")
                check(f["Boja"] == "BELA" && f["Godina proizvodnje"] == "2018", "vehicle 72 merge + 2-byte tag")
                check(f["Broj šasije"] == "TMBJJ7NE0J0123456", "vehicle VIN")
                check(d.field("Vlasnik") == "PETAR PETROVIĆ" && d.field("Marka i model") == "ŠKODA OCTAVIA", "vehicle composite fields")
                check(AutoType.values(d, fields: ["Registarska oznaka", "Godina proizvodnje"]) == ["BG123AB", "2018"], "vehicle typing")
                let wv = WordTemplate.values(nil, vehicle: d)
                check(wv["registarska_oznaka"] == "BG123AB" && wv["broj_sasije"] == "TMBJJ7NE0J0123456" && wv["ime"] == nil, "vehicle word marks")
            } catch { check(false, "vehicle read: \(error)") }
            if let n = try? BER.parse(ber([0x71], txt([0x81], "NS001AA") + txt([0x8D], "99991231"))) {
                let v = VehicleCard.make(n)
                check(v.expiry == VehicleCard.noEnd && v.daysLeft == nil, "vehicle without end date \(v.expiry)")
            } else { check(false, "vehicle 9999 parse") }

            // --dump: capture, replay and anonymize give the same document; the transport refuses VERIFY
            for (name, card) in [("id", id), ("medical", med), ("vehicle", veh)] as [(String, CardIO)] {
                do {
                    let original = try await CardReader(io: card).read()
                    let dump = await Dump.capture(card)
                    let replay = try await CardReader(io: DumpCard(dump)).read()
                    check(dump.document == original.kind.rawValue, "dump \(name) recognised")
                    check(replay.groups.flatMap(\.fields) == original.groups.flatMap(\.fields) && replay.photo == original.photo, "dump \(name) replay")
                    let anon = Dump.anonymize(dump)
                    let a = try await CardReader(io: DumpCard(anon)).read()
                    let values = Set(original.groups.flatMap(\.fields).map(\.value).filter { $0.count > 3 })
                    let leaked = a.groups.flatMap(\.fields).map(\.value).filter { values.contains($0) && !["Републички фонд за здравствено осигурање", "Muško", "Žensko", "Muški", "Ženski"].contains($0) }
                    check(a.kind == original.kind && a.groups.flatMap(\.fields).count == original.groups.flatMap(\.fields).count, "dump \(name) anonymized structure")
                    check(leaked.isEmpty && anon.transcript == nil, "dump \(name) anonymized leaks \(leaked)")
                } catch { check(false, "dump \(name): \(error)") }
            }
            check((try? await RecordingIO(id).transmit(APDU.build(0x00, 0x20, 0x00, 0x80))) == nil, "dump refuses VERIFY")
            // Backup: round trip, wrong password, the read list stays out, settings come back
            do {
                let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("eisprava-backup-test-\(UUID().uuidString)")
                let src = root.appendingPathComponent("src"), dst = root.appendingPathComponent("dst")
                try fm.createDirectory(at: src.appendingPathComponent("korisnici-slike"), withIntermediateDirectories: true)
                try Data("[{\"ime\":\"Petar\"}]".utf8).write(to: src.appendingPathComponent("korisnici.json"))
                try Data([0xFF, 0xD8, 0xFF, 0x01]).write(to: src.appendingPathComponent("korisnici-slike/a.jpg"))
                try Data("[]".utf8).write(to: src.appendingPathComponent("ocitano-2026-12-06.json"))
                let from = UserDefaults(suiteName: "eisprava-test-from")!, to = UserDefaults(suiteName: "eisprava-test-to")!
                from.set(41, forKey: "workOrderLastNumber"); from.set("Primer doo", forKey: "form.workorder.firm"); from.set("x", forKey: "licenseToken")
                let sealed = try Backup.seal(Backup.collect(from: src, defaults: from), password: "lozinka123")
                check((try? Backup.open(sealed, password: "pogresna1")) == nil, "backup wrong password")
                check((try? Backup.seal(Backup.Payload(), password: "kratka")) == nil, "backup short password")
                let p = try Backup.open(sealed, password: "lozinka123")
                check(p.files.keys.sorted() == ["korisnici-slike/a.jpg", "korisnici.json"], "backup files \(p.files.keys.sorted())")
                try Backup.restore(p, into: dst, defaults: to)   // dst does not exist: nothing goes to the Trash
                check(fm.contents(atPath: dst.appendingPathComponent("korisnici-slike/a.jpg").path) == Data([0xFF, 0xD8, 0xFF, 0x01]), "backup restore photo")
                check(to.integer(forKey: "workOrderLastNumber") == 41 && to.string(forKey: "form.workorder.firm") == "Primer doo" && to.object(forKey: "licenseToken") == nil, "backup restore settings")
                UserDefaults.standard.removePersistentDomain(forName: "eisprava-test-from"); UserDefaults.standard.removePersistentDomain(forName: "eisprava-test-to")
                try? fm.removeItem(at: root)
            } catch { check(false, "backup: \(error)") }
            check(Script.cyrillic("uključite „eIsprava“") == "укључите „eIsprava“", "brand stays Latin \(Script.cyrillic("uključite „eIsprava“"))")
            check(License.trialColor(30) == .green && License.trialColor(16) == .green && License.trialColor(15) == .orange
                  && License.trialColor(6) == .orange && License.trialColor(5) == .red && License.trialColor(0) == .red, "trial colors")

            check(Script.cyrillic("Ime jednog roditelja") == "Име једног родитеља", "cyrillic \(Script.cyrillic("Ime jednog roditelja"))")
            check(Script.cyrillic("JMBG") == "ЈМБГ" && Script.cyrillic("Nj") == "Њ", "acronym")
            check(Script.cyrillic("Datum promene adrese") == "Датум промене адресе", "cyrillic 2")
            check(Script.cyrillic("Čitač: \(verbatim("Generic EMV Smartcard Reader")) radi") == "Читач: \(verbatim("Generic EMV Smartcard Reader")) ради", "verbatim stays Latin")
            check(Script.cyrillic("Word (.docx, .doc), RTF i HTML") == "Word (.docx, .doc), RTF и HTML", "formats stay Latin")
            check(Script.latin("ЉУБИЦА Њежић, Џаковић") == "LJUBICA Nježić, Džaković", "latin \(Script.latin("ЉУБИЦА Њежић, Џаковић"))")
            check(Script.cyrillic("Prijava u Safari-ju preko eid.gov.rs i ConsentID, fajl test.pdf") == "Пријава у Safari-ју преко eid.gov.rs и ConsentID, фајл test.pdf",
                  "cyrillic keeps names \(Script.cyrillic("Prijava u Safari-ju preko eid.gov.rs i ConsentID, fajl test.pdf"))")
            check(Script.cyrillic("u Finderu") == "у Finderu" && Script.cyrillic("Mobilna") == "Мобилна", "inflected name \(Script.cyrillic("u Finderu"))")
            check(HistoryView.cards(1) == "kartica" && HistoryView.cards(3) == "kartice" && HistoryView.cards(12) == "kartica" && HistoryView.cards(22) == "kartice", "card plural")
            check(Script.cyrillic("Tablice BG123AB, šasija TMBJJ7NE0J0123456") == "Таблице BG123AB, шасија TMBJJ7NE0J0123456", "codes stay")
            check(Script.value(Field(label: "Model", value: "OCTAVIA")) == "OCTAVIA", "model stays")
            check(Script.cyrillic("LibreOffice, iPhone i GitHub") == "LibreOffice, iPhone и GitHub", "camel names stay Latin")
            check(Script.cyrillic("fajl (.pdf) ili .docx, 15 EUR") == "фајл (.pdf) или .docx, 15 EUR", "extensions stay \(Script.cyrillic("fajl (.pdf) ili .docx, 15 EUR"))")
            check(Script.cyrillic("eUprava") == "еУправа" && Script.latin(Script.cyrillic("Ljubav i džem")) == "Ljubav i džem", "round trip")
            check(CardReader.padPIN("1234") == [0x31, 0x32, 0x33, 0x34, 0, 0, 0, 0], "pin pad")
            check(!CardReader.validPIN("12a4") && CardReader.validPIN("1234") && !CardReader.validPIN("123456789"), "pin validation")
            check(CardReader.triesLeft([0x63, 0xC2]) == 2, "pin tries")
            check(APDU.build(0x00, 0xB0, 0x01, 0x02, le: 256) == [0x00, 0xB0, 0x01, 0x02, 0x00], "apdu le 256")

            // Serbian issuers: every certificate parses and each intermediate chains to a bundled root
            let roots = TrustAnchors.roots.compactMap(PDFSignatureCheck.cert)
            check(roots.count == TrustAnchors.roots.count && TrustAnchors.intermediates.allSatisfy { PDFSignatureCheck.cert($0) != nil }, "trust anchors parse")
            for b64 in TrustAnchors.intermediates {
                guard let c = PDFSignatureCheck.cert(b64) else { continue }
                let (t, serbian) = PDFSignatureCheck.evaluate(leaf: c, others: [], roots: roots, signedAt: nil)
                check(t == .trusted && serbian, "intermediate chains: \(SecCertificateCopySubjectSummary(c) as String? ?? "?") \(t)")
            }
            check(PDFSignatureCheck.pdfDate("D:20261201022028+01'00'")?.timeIntervalSince1970 == 1796088028, "pdf date")
            check(PDFSignatureCheck.unescape("D\\07220261201") == "D:20261201", "pdf string escape")

            // Signed PDF fixtures (Tests/pdf, test CA): present when run from the repository (build.sh)
            if let root = FileManager.default.contents(atPath: "Tests/pdf/root.der").flatMap({ SecCertificateCreateWithData(nil, $0 as CFData) }) {
                func sigs(_ f: String, anchor: Bool = true) -> [PDFSignature] {
                    PDFSignatureCheck.check(FileManager.default.contents(atPath: "Tests/pdf/\(f).pdf") ?? Data(), extraAnchors: anchor ? [root] : [])
                }
                let ok = sigs("signed-pades")
                check(ok.count == 1 && ok[0].allGood && ok[0].signer == "Petar Petrovic TEST" && ok[0].signedAt != nil, "pdf signed ok")
                check(sigs("signed-pades", anchor: false).first?.trust == .unknownIssuer, "pdf unknown issuer")
                let two = sigs("signed-twice")
                check(two.count == 2 && two[0].coverage == .laterSignatures && two[1].coverage == .wholeDocument && two.allSatisfy(\.allGood), "pdf two signatures")
                check(sigs("modified-after").first?.coverage == .laterChanges, "pdf changed after signing")
                check(sigs("tampered").first?.integrity == .broken, "pdf tampered")

                // Signing end to end: virtual ID card (PIN, MSE, PSO with the test key) -> CMS -> PDF -> verification
                let fm = FileManager.default
                do {
                if let key = fm.contents(atPath: "Tests/pdf/test-signer-key.der"), let userDER = fm.contents(atPath: "Tests/pdf/user.der"),
                   let intCert = fm.contents(atPath: "Tests/pdf/int.der").flatMap({ SecCertificateCreateWithData(nil, $0 as CFData) }),
                   let privKey = SecKeyCreateWithData(key as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil) {
                    let id20 = [UInt8](repeating: 0xAB, count: 20)
                    let card = VirtualCard(atr: [0x3B], files: [
                        [0x8F, 0xFF]: [0x02, 0x00, 0x01, 0x60, 0x02, 0x60],
                        [0x60, 0x01]: [0x01, 0x71, 0x02, 0x00, 20] + id20,      // certificate meta
                        [0x60, 0x02]: [0x02, 0x71, 0x10, 0x00, 20] + id20,      // public key meta
                        [0x71, 0x02]: [UInt8](repeating: 0, count: 6) + [0x78, 0x9C] + [UInt8](try! (userDER as NSData).compressed(using: .zlib) as Data),
                        [0x71, 0x10]: [0x00, 0x05, 0x00, 0x60, 0x05],
                    ], apps: [[0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x49, 0x44, 0x01],
                              [0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35]])
                    card.rawRSA = { block in [UInt8]((SecKeyCreateSignature(privKey, .rsaSignatureRaw, Data(block) as CFData, nil) as Data?) ?? Data()) }
                    let reader = CardReader(io: card)
                    let ids = try await reader.identities()
                    check(ids.count == 1 && ids[0].keyFile == [0x60, 0x05], "card identity with key file")
                    for name in ["plain", "objstm", "signed-pades"] {
                        let pdf = fm.contents(atPath: "Tests/pdf/\(name).pdf") ?? Data()
                        let r = try await PDFSigner.sign(pdf, certificate: userDER, name: "Петар Петровић", reason: "Test", location: nil,
                                                         extraAnchors: [intCert]) { try await reader.signRaw($0, keyFile: [0x60, 0x05], pin: "1234") }
                        let all = PDFSignatureCheck.check(r.pdf, extraAnchors: [intCert])
                        check(all.last?.allGood == true && all.last?.coverage == .wholeDocument && all.dropLast().allSatisfy { $0.integrity == .intact },
                              "sign \(name): \(all.map { "\($0.integrity)/\($0.trust)/\($0.coverage)" })")
                    }
                    // The first signature certifies (DocMDP 2); a second signature is still allowed and the content stays checked
                    let first = try await PDFSigner.sign(fm.contents(atPath: "Tests/pdf/plain.pdf") ?? Data(), certificate: userDER, name: "A",
                                                         reason: nil, location: nil, extraAnchors: [intCert]) { try await reader.signRaw($0, keyFile: [0x60, 0x05], pin: "1234") }
                    check(first.check?.certification == 2, "first signature certifies")
                    let second = try await PDFSigner.sign(first.pdf, certificate: userDER, name: "B", reason: nil, location: nil,
                                                          stamp: ["x", "y", "z", "w"], extraAnchors: [intCert]) { try await reader.signRaw($0, keyFile: [0x60, 0x05], pin: "1234") }
                    let both = PDFSignatureCheck.check(second.pdf, extraAnchors: [intCert])
                    check(both.count == 2 && both[0].coverage == .laterSignatures && both[0].allGood && both[1].certification == nil,
                          "certified then signed: \(both.map { "\($0.coverage)/\(String(describing: $0.certification))" })")
                    // A metadata change after a certified signature breaks the certification
                    var changed = first.pdf
                    changed.append(Data("\n99 0 obj\n<< /Title (x) >>\nendobj\n".utf8))
                    check(PDFSignatureCheck.check(changed, extraAnchors: [intCert]).first?.allGood == false, "certified document changed")
                    // ePorezi XML signature: enveloped, digest of the unchanged document, rest of the file untouched
                    let form = Data("<?xml version=\"1.0\"?>\n<P xmlns=\"urn:p\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><A>Ћ &amp; Ž</A><B/></P>".utf8)
                    let signedXML = try await XMLDSig.sign(form, certificate: userDER) { try await reader.signRaw($0, keyFile: [0x60, 0x05], pin: "1234") }
                    let sx = String(decoding: signedXML, as: UTF8.self)
                    let orig = try XMLDocument(data: form, options: [.nodePreserveWhitespace]).canonicalXMLStringPreservingComments(false)
                    let dig = Data(SHA256.hash(data: Data(orig.utf8))).base64EncodedString()
                    check(sx.contains("<DigestValue>\(dig)</DigestValue>") && sx.hasPrefix(String(decoding: form.dropLast(4), as: UTF8.self))
                          && sx.hasSuffix("</Signature></P>") && sx.contains("SERIALNUMBER=PNORS"), "ePorezi XML signature")
                    // Visible stamp on the last page keeps the signature whole
                    let vis = try await PDFSigner.sign(fm.contents(atPath: "Tests/pdf/plain.pdf") ?? Data(), certificate: userDER, name: "Петар Петровић",
                                                       reason: nil, location: nil, stamp: ["Elektronski potpisao", "Petar Petrović", "Datum", "Elektronski potpis"],
                                                       extraAnchors: [intCert]) { try await reader.signRaw($0, keyFile: [0x60, 0x05], pin: "1234") }
                    let visDoc = PDFDocument(data: vis.pdf)
                    check(vis.check?.allGood == true && visDoc.flatMap { $0.page(at: $0.pageCount - 1) }?.annotations.contains { $0.bounds.width > 100 } == true,
                          "visible signature")
                    // Wrong PIN uses one try; with one try left the PIN is never sent
                    do { _ = try await reader.signRaw([UInt8](repeating: 1, count: 256), keyFile: [0x60, 0x05], pin: "9999"); check(false, "wrong pin accepted") }
                    catch CardError.pinWrong(let n) { check(n == 2, "wrong pin tries \(n)") }
                    card.tries = 1
                    let sentBefore = card.pinSent
                    do { _ = try await reader.signRaw([UInt8](repeating: 1, count: 256), keyFile: [0x60, 0x05], pin: "1234"); check(false, "last try used") }
                    catch CardError.pinLastTry { check(card.pinSent == sentBefore, "pin sent on last try") }
                } else { check(false, "signing fixtures missing") }
                } catch { check(false, "signing: \(error)") }
            } else {
                print("note: Tests/pdf not found, PDF fixtures skipped")
            }

            print(failures == 0 ? "SELF-TEST OK" : "SELF-TEST FAILED (\(failures))")
            exit(failures == 0 ? 0 : 1)
        }
        sem.wait()
    }
}

// MARK: - Probe (--probe): reads the real card, prints field labels with masked values.

enum Probe {
    static func mask(_ s: String) -> String { s.isEmpty ? "" : String(s.prefix(1)) + String(repeating: "•", count: max(0, s.count - 1)) }

    /// Field labels with masked values (also used by --dump-replay).
    static func printDocument(_ d: CardDocument) {
        print("kind:", d.kind.rawValue, "| photo bytes:", d.photo?.count ?? 0,
              "| photo decodes:", d.photo.flatMap { NSImage(data: $0) } != nil, "| daysLeft:", d.daysLeft.map(String.init) ?? "nil")
        for g in d.groups { print("[\(g.title)]"); for f in g.fields {
            // dates are not personal: show the year so expiry parsing can be checked
            let shown = f.label.hasPrefix("Važi") || f.label.hasPrefix("Datum izdavanja") ? String(f.value.suffix(5)) : mask(f.value)
            print("  \(f.label): \(shown) (\(f.value.count))")
        } }
    }

    static func run() {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let (card, atr, name) = try await CardSession.open()
                print("reader:", name, "atr:", Hex.s(atr))
                defer { card.endSession() }
                var reader = CardReader(io: SmartCardIO(card: card, atr: atr))
                reader.progress = { print("step:", $0.title) }
                let d = try await reader.read()
                printDocument(d)
                if d.kind != .medical {
                    print("pin tries left:", (try? await reader.pinTriesLeft()).flatMap { $0 }.map(String.init) ?? "nil")
                    for (c, key) in (try? await reader.identities()) ?? [] {
                        let leaf = SecCertificateCreateWithData(nil, c.der as CFData)!
                        let (trust, serbian) = PDFSignatureCheck.evaluate(leaf: leaf, others: TrustAnchors.intermediates.compactMap(PDFSignatureCheck.cert),
                                                                          roots: TrustAnchors.roots.compactMap(PDFSignatureCheck.cert), signedAt: nil)
                        print("identity: key file", key.map { $0.map { String(format: "%02X", $0) }.joined() } ?? "none", "| chain:", trust, "| Serbian root:", serbian,
                              "| intermediate bundled:", !CMSBuilder.chain(for: leaf).isEmpty)
                        print("cert:", mask(c.subject), "| issuer:", c.issuer, "| until:", c.expiryText,
                              "| signingOnly:", c.signingOnly, "| nonRep:", c.nonRepudiation ?? false, "| qualified:", c.qualified, "| bytes:", c.der.count)
                    }
                }
                exit(0)
            } catch { print("ERROR:", error.localizedDescription, error); exit(1) }
        }
        sem.wait()
    }
}

// MARK: - Verify (--verify-pdf file.pdf [extra-anchor.der]): prints what the "Provera potpisa" screen shows.

enum VerifyCLI {
    static func run(_ args: [String]) {
        guard let pdf = FileManager.default.contents(atPath: args[0]) else { print("cannot read", args[0]); exit(1) }
        let extra = args.dropFirst().compactMap { FileManager.default.contents(atPath: $0) }.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        let sigs = PDFSignatureCheck.check(pdf, extraAnchors: extra)
        print("signatures:", sigs.count)
        for s in sigs {
            print("- signer: \(s.signer) | issuer: \(s.issuer) | integrity: \(s.integrity) | trust: \(s.trust) | coverage: \(s.coverage)",
                  "| qualified: \(s.qualified) | time: \(s.signedAt.map { "\($0)" } ?? "nil") (\(s.timeSource.map { "\($0)" } ?? "-")) | ts: \(s.isDocumentTimestamp) | ok: \(s.allGood)")
        }
        exit(0)
    }
}

// MARK: - Sign with a software key (--sign-pdf-with-key in.pdf out.pdf key-pkcs1.der cert.der anchor.der), for testing the PDF/CMS path without a card.

enum SignCLI {
    static func softwareSigner(_ keyDER: Data) -> ([UInt8]) async throws -> [UInt8] {
        let key = SecKeyCreateWithData(keyDER as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil)
        return { block in
            guard let key, let sig = SecKeyCreateSignature(key, .rsaSignatureRaw, Data(block) as CFData, nil) else { throw PDFError.malformed("test key") }
            return [UInt8](sig as Data)
        }
    }

    static func run(_ a: [String]) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let fm = FileManager.default
                guard let pdf = fm.contents(atPath: a[0]), let key = fm.contents(atPath: a[2]), let cert = fm.contents(atPath: a[3]),
                      let anchor = fm.contents(atPath: a[4]).flatMap({ SecCertificateCreateWithData(nil, $0 as CFData) }) else { print("cannot read inputs"); exit(1) }
                let stamp = CommandLine.arguments.contains("--visible") ? SignatureStamp.lines(name: "Petar Petrović", qualified: true) : nil
                let r = try await PDFSigner.sign(pdf, certificate: cert, name: "Petar Petrović", reason: "Test potpisa", location: "Beograd",
                                                 stamp: stamp, timestamp: CommandLine.arguments.contains("--timestamp"),
                                                 extraAnchors: [anchor], rawSign: softwareSigner(key))
                if CommandLine.arguments.contains("--timestamp") { print("timestamped:", r.timestamped, "| time source:", r.check?.timeSource.map { "\($0)" } ?? "-") }
                try r.pdf.write(to: URL(fileURLWithPath: a[1]))
                print("signed:", a[1], "| integrity:", r.check.map { "\($0.integrity)" } ?? "-", "| trust:", r.check.map { "\($0.trust)" } ?? "-")
                exit(0)
            } catch { print("ERROR:", error.localizedDescription); exit(1) }
        }
        sem.wait()
    }
}
