import CryptoTokenKit
import SwiftUI

/// TKSmartCard as CardIO. Session is opened by the caller.
struct SmartCardIO: CardIO {
    let card: TKSmartCard
    let atr: [UInt8]
    func transmit(_ apdu: [UInt8]) async throws -> [UInt8] {
        do { return [UInt8](try await card.transmit(Data(apdu))) } catch { throw CardError.io("veza sa čitačem") }
    }
}

enum ReaderState: Equatable {
    case noReader
    case waitingForCard
    case unreadableCard
    case reading(ReadStep)
    case read
    case failed(String)
}

/// Watches readers and cards, reads a card as soon as it is inserted.
@MainActor
final class CardMonitor: ObservableObject {
    @Published var state: ReaderState = .noReader
    @Published var readerName = ""
    @Published var history: [CardDocument] = [] {
        didSet { if !isDemo { HistoryStore.save(history) } }
    }
    private var isDemo = false
    @Published var current: CardDocument?
    /// PIN tries left on the card in the reader; nil when unknown or no card.
    @Published var pinTries: Int?
    @Published var route: Route? = .live

    private let manager = TKSmartCardSlotManager.default
    private var namesObs: NSKeyValueObservation?
    private var stateObs: NSKeyValueObservation?
    private var slot: TKSmartCardSlot?

    init(demo: Bool = false) {
        if demo { isDemo = true; loadDemo(); return }
        history = HistoryStore.loadToday()
        // KVO callbacks go through the main queue (FIFO), so slot states are handled in the order they happen.
        namesObs = manager?.observe(\.slotNames, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.pickReader() } }
        }
        // A slot object can stop reporting changes (reader or smart card service restarted) while the
        // reader name stays the same; the app then waits for a card that is already in. Every 2 s the
        // real slot state is compared with the screen and the reader is attached again on a mismatch.
        watchdog = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSlot() }
        }
    }

    /// ATR of the card in the reader, hex (for reports).
    var slotATR: String? { slot?.atr.map { $0.bytes.map { String(format: "%02X", $0) }.joined() } }

    private var watchdog: Timer?
    private var readTask: Task<Void, Never>?

    private func pickReader() {
        guard let name = manager?.slotNames.first else {
            slot = nil; stateObs = nil; readerName = ""
            state = .noReader
            // Something that looks like a card reader is on USB, but macOS lists no reader: report it
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                guard let self, self.state == .noReader, Support.autoReportOn else { return }
                Task.detached(priority: .utility) {
                    let usb = CardMonitor.usbReaders()
                    guard usb.hasPrefix("USB:"), !usb.contains("nijedan uređaj") else { return }
                    await MainActor.run {
                        Support.autoReport("usb|\(usb)", "Čitač je priključen na USB, ali ga macOS ne prikazuje kao čitač kartica.", monitor: self)
                    }
                }
            }
            return
        }
        readerName = name
        manager?.getSlot(withName: name) { [weak self] s in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.attach(s) } }
        }
    }

    private func attach(_ s: TKSmartCardSlot?) {
        slot = s
        stateObs = s?.observe(\.state, options: [.initial, .new]) { [weak self] slot, _ in
            let st = slot.state
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.slotChanged(st) } }
        }
    }

    private func checkSlot() {
        guard readTask == nil, let name = manager?.slotNames.first else { return }
        let shown = state
        manager?.getSlot(withName: name) { [weak self] fresh in
            let real = fresh?.state
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.readTask == nil, self.state == shown else { return }
                    let stale: Bool = switch (shown, real) {
                    case (.waitingForCard, .validCard?), (.waitingForCard, .muteCard?), (.noReader, .validCard?): true
                    case (.read, .empty?), (.read, .missing?), (.unreadableCard, .empty?), (.failed, .empty?): true
                    default: false
                    }
                    if stale { self.readerName = name; self.attach(fresh) }
                }
            }
        }
    }

    private func slotChanged(_ st: TKSmartCardSlot.State) {
        // A card just went in (the slot was empty): the app comes in front of other apps
        if st == .probing || st == .validCard, state == .waitingForCard || state == .noReader { MainWindow.cardInserted() }
        switch st {
        // Card or reader removed: clear the right side, the read list stays in the sidebar
        case .missing: generation += 1; current = nil; pinTries = nil; state = .noReader
        case .empty: generation += 1; current = nil; pinTries = nil; state = .waitingForCard
        case .probing: state = .reading(.detect)
        case .muteCard:
            // Usually a card inserted the wrong way: no report (only an unsupported reader is reported)
            state = .unreadableCard
        case .validCard: readNow()
        @unknown default: break
        }
    }

    /// Every insertion and removal gets a new number; a read finishing for an older one is dropped,
    /// so a card swapped during reading never shows the previous card.
    private var generation = 0

    func readNow() {
        guard let slot else { return }
        generation += 1
        let gen = generation
        readTask?.cancel()
        state = .reading(.detect)
        let atr = [UInt8](slot.atr?.bytes ?? Data())
        readTask = Task {
            defer { if gen == generation { readTask = nil } }
            var lastError: Error?
            // Right after insertion the system card driver can hold the reader for a moment: retry
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(800)) }
                guard gen == generation, let card = slot.makeSmartCard() else { return }
                do {
                    let doc = try await withSession(card) { io in
                        var reader = CardReader(io: SmartCardIO(card: card, atr: atr))
                        reader.progress = { step in Task { @MainActor in if gen == self.generation { self.state = .reading(step) } } }
                        return try await reader.read()
                    }
                    guard gen == generation else { return }
                    finishRead(doc)
                    return
                } catch {
                    lastError = error
                    if case CardError.unknownCard = error { break }
                }
            }
            guard gen == generation else { return }
            state = .failed(lastError?.localizedDescription ?? "Čitanje nije uspelo.")
        }
    }

    private func finishRead(_ doc: CardDocument) {
        current = doc
        ProcessingLog.add("Očitana kartica", doc)
        // The same card read again moves to the top instead of a second row
        if License.shared.allows(.history) {
            history.removeAll { $0.sameData(as: doc) }
            history.insert(doc, at: 0)
        }
        if case .doc = route { route = .live }
        state = .read
        // Only on the reader screen: guest registration and contracts read cards for other work
        let onReader: Bool = switch route { case nil, .live?, .doc?: true; default: false }
        if onReader && UserDefaults.standard.bool(forKey: Output.autoPrintKey) && License.shared.allows(.autoPrint) {
            Output.print(doc, cyrillic: Script.isCyrillic, instant: true)
        }
        if doc.kind != .medical && doc.kind != .vehicle {
            refreshCertificateAutoSelect()
            // Outside the read: the next card can be read while this one's certificates load
            let id = doc.id
            Task { await self.loadCertificatesAndPIN(for: id) }
        }
    }

    /// Certificates and the PIN counter, read in a second session so the personal data shows first.
    /// The card driver reads the same card right after insertion, so a busy reader is retried.
    /// Each part is kept on its own: a failed certificate read does not hide the PIN counter.
    private func loadCertificatesAndPIN(for id: UUID) async {
        var needCerts = true, needPIN = true
        for attempt in 0..<5 where needCerts || needPIN {
            // A pause before each try, the first one too: the card driver waits for the card at insertion
            // and gets it only between the app's sessions
            try? await Task.sleep(for: .seconds(attempt == 0 ? 1 : 1.5))
            guard current?.id == id else { return }
            if needPIN, let t = try? await withCard({ try await $0.pinTriesLeft() }) {
                pinTries = t; needPIN = false
            }
            if needCerts, let certs = try? await withCard({ try await $0.certificates() }), !certs.isEmpty {
                if let i = history.firstIndex(where: { $0.id == id }) { history[i].certificates = certs }
                if current?.id == id { current?.certificates = certs }
                needCerts = false
            }
        }
    }

    /// Runs `body` inside an exclusive card session.
    func withCard<T>(_ body: (CardReader) async throws -> T) async throws -> T {
        guard let slot, let card = slot.makeSmartCard() else {
            throw CardError.io("kartica nije u čitaču")
        }
        let io = SmartCardIO(card: card, atr: [UInt8](slot.atr?.bytes ?? Data()))
        return try await withSession(card) { _ in try await body(CardReader(io: io)) }
    }

    private func withSession<T>(_ card: TKSmartCard, _ body: (TKSmartCard) async throws -> T) async throws -> T {
        do {
            guard try await card.beginSession() else { throw CardError.io("čitač je zauzet") }
        } catch let e as CardError { throw e } catch {
            throw CardError.io("čitač je zauzet, zatvorite Firefox i pokušajte ponovo")
        }
        defer { card.endSession() }
        return try await body(card)
    }

    /// "Bez prozora za izbor sertifikata" is on unless the user turned it off. After each ID card
    /// read, point it at this card's certificate (the driver publishes it a moment after insertion).
    private func refreshCertificateAutoSelect() {
        guard !UserDefaults.standard.bool(forKey: "autoSelectOff") else { return }
        Task.detached(priority: .utility) {
            for _ in 0..<6 {
                try? await Task.sleep(for: .seconds(2))
                if await CertificateAutoSelect.enableInBackground() { return }
            }
        }
    }

    func remove(_ doc: CardDocument) {
        history.removeAll { $0.id == doc.id }
        if current?.id == doc.id { current = nil }
        if route == .doc(doc.id) { route = .live }
    }

    /// Empties the read list. The card in the reader stays on screen.
    func clearHistory() {
        history.removeAll()
        ProcessingLog.add("Obrisana lista očitanih")
        if case .doc = route { route = .live }
    }

    // MARK: Demo data for screenshots (--demo). All values are invented.

    private func loadDemo() {
        readerName = "Demo čitač"
        let id = CardDocument(kind: .id, givenName: "Петар", surname: "Петровић", personalNumber: "0101990710020",
                              photo: nil, expiry: "01.01.2030.", groups: [
            FieldGroup(title: "Podaci o građaninu", fields: [
                Field(label: "Prezime", value: "Петровић"), Field(label: "Ime", value: "Петар"),
                Field(label: "Ime jednog roditelja", value: "Марко"), Field(label: "Datum rođenja", value: "01.01.1990."),
                Field(label: "Mesto rođenja, opština i država", value: "BEOGRAD, SAVSKI VENAC, SRBIJA"),
                Field(label: "Prebivalište i adresa stana", value: "BEOGRAD, VRAČAR, KRUNSKA 12/3/7"),
                Field(label: "Datum promene adrese", value: "15.03.2021."), Field(label: "JMBG", value: "0101990710020"),
                Field(label: "Pol", value: "M"),
            ]),
            FieldGroup(title: "Podaci o dokumentu", fields: [
                Field(label: "Dokument izdaje", value: "PU ZA GRAD BEOGRAD"), Field(label: "Broj dokumenta", value: "012345678"),
                Field(label: "Datum izdavanja", value: "01.01.2020."), Field(label: "Važi do", value: "01.01.2030."),
            ]),
        ])
        var idDoc = id
        idDoc.certificates = Data(base64Encoded: SelfTest.loginCertB64).flatMap(CertInfo.init(der:)).map { [$0] }
        pinTries = 3
        let med = CardDocument(kind: .medical, givenName: "Јелена", surname: "Јовановић", personalNumber: "1505985715123",
                               photo: nil, expiry: "31.12.2027.", groups: [
            FieldGroup(title: "Osiguranik", fields: [
                Field(label: "Prezime", value: "Јовановић"), Field(label: "Ime", value: "Јелена"),
                Field(label: "Datum rođenja", value: "15.05.1985."), Field(label: "JMBG", value: "1505985715123"),
                Field(label: "LBO", value: "12345678901"),
            ]),
            FieldGroup(title: "Osiguranje", fields: [Field(label: "Overena do (upisano na kartici)", value: "30.06.2026.")]),
        ])
        let car = CardDocument(kind: .vehicle, givenName: "BG123AB", surname: "ŠKODA OCTAVIA", personalNumber: "TMBJJ7NE0J0123456",
                               photo: nil, expiry: VehicleCard.noEnd, groups: [
            FieldGroup(title: "Podaci o dokumentu", fields: [
                Field(label: "Registarska oznaka", value: "BG123AB"), Field(label: "Datum izdavanja", value: "10.03.2021."),
                Field(label: "Važi do", value: VehicleCard.noEnd), Field(label: "Saobraćajnu izdao", value: "PU ZA GRAD BEOGRAD"),
            ]),
            FieldGroup(title: "Vlasnik", fields: [
                Field(label: "Prezime ili naziv", value: "PETROVIĆ"), Field(label: "Ime", value: "PETAR"),
                Field(label: "Adresa", value: "BEOGRAD, KRUNSKA 12"),
            ]),
            FieldGroup(title: "Vozilo", fields: [
                Field(label: "Marka", value: "ŠKODA"), Field(label: "Model", value: "OCTAVIA"), Field(label: "Kategorija", value: "PUTNIČKO VOZILO"),
                Field(label: "Godina proizvodnje", value: "2018"), Field(label: "Boja", value: "BELA"),
                Field(label: "Broj šasije", value: "TMBJJ7NE0J0123456"), Field(label: "Zapremina motora (cm³)", value: "1598"),
                Field(label: "Snaga motora (kW)", value: "85"), Field(label: "Pogonsko gorivo", value: "DIZEL"),
            ]),
        ])
        history = [idDoc, med, car]
        current = CommandLine.arguments.contains("--demo-vehicle") ? car : idDoc
        state = .read
    }
}

// MARK: - Read list kept until the end of the day

/// Keeps today's read list in Application Support (readable only by this user),
/// so it survives closing the app. Lists from earlier days are deleted at launch.
/// Turned off with the "keepHistory" setting.
enum HistoryStore {
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    /// Data folder of versions before 2.32 (app name "Čitač lične karte").
    static let legacyDir = support.appendingPathComponent("Citac licne karte", isDirectory: true)
    /// Read list, member and vehicle registries, work order numbers. The old folder is moved here
    /// once; if the move fails the old folder keeps being used, so no data is ever left behind.
    /// Only the installed .app moves it: a debug binary or the self-test must never touch real data.
    static let dir: URL = {
        let new = support.appendingPathComponent("eIsprava", isDirectory: true)
        let fm = FileManager.default
        guard Bundle.main.bundleURL.pathExtension == "app", !CommandLine.arguments.contains("--self-test"),
              !fm.fileExists(atPath: new.path), fm.fileExists(atPath: legacyDir.path) else { return new }
        return (try? fm.moveItem(at: legacyDir, to: new)) != nil ? new : legacyDir
    }()
    static var enabled: Bool { UserDefaults.standard.object(forKey: "keepHistory") as? Bool ?? true }

    private static func file(_ day: Date = Date()) -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return dir.appendingPathComponent("ocitano-\(f.string(from: day)).json")
    }

    static func loadToday() -> [CardDocument] {
        let fm = FileManager.default
        let today = file().lastPathComponent
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix("ocitano-") && f != today {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
        guard enabled, let data = try? Data(contentsOf: file()) else { return [] }
        return (try? JSONDecoder().decode([CardDocument].self, from: data)) ?? []
    }

    static func save(_ docs: [CardDocument]) {
        let fm = FileManager.default
        guard enabled, !docs.isEmpty else { try? fm.removeItem(at: file()); return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(docs) else { return }
        fm.createFile(atPath: file().path, contents: data, attributes: [.posixPermissions: 0o600])
    }
}
