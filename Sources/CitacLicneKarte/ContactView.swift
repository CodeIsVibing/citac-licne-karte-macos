import SwiftUI

/// Messages to the developer: mostly wishes for new features, also reports for a reader or card
/// the app does not know. Sent to a small Cloudflare Worker (worker/) that emails them; the
/// destination address is not in the app. Reports carry technical data only, never card data.
enum Support {
    static let endpoint = URL(string: "https://citac-licne-karte-kontakt.akl-okidac.workers.dev/poruka")!

    /// Random id made once per Mac: messages from the same installation can be matched, without any personal data.
    static var installID: String {
        if let id = UserDefaults.standard.string(forKey: "installID") { return id }
        let id = String(UUID().uuidString.prefix(8))
        UserDefaults.standard.set(id, forKey: "installID")
        return id
    }

    static let autoReportKey = "autoReport"
    static var autoReportOn: Bool { UserDefaults.standard.object(forKey: autoReportKey) as? Bool ?? true }

    /// Sends a technical report on its own, once per problem (key) on this Mac, when the setting is on.
    /// Used for cards the app does not recognize and readers macOS does not see. No card data is sent.
    @MainActor static func autoReport(_ key: String, _ summary: String, monitor: CardMonitor) {
        guard autoReportOn else { return }
        var sent = Set(UserDefaults.standard.stringArray(forKey: "autoReportsSent") ?? [])
        guard !sent.contains(key) else { return }
        sent.insert(key)
        UserDefaults.standard.set(Array(sent), forKey: "autoReportsSent")
        Task {
            let details = await monitor.diagnostics()
            do {
                try await send(kind: "auto", text: summary, email: UserDefaults.standard.string(forKey: "contactEmail") ?? "", details: details)
            } catch {
                // Not sent (offline): forget the key so the next occurrence tries again
                sent.remove(key)
                UserDefaults.standard.set(Array(sent), forKey: "autoReportsSent")
            }
        }
    }

    static func send(kind: String, text: String, email: String, details: String?) async throws {
        var req = URLRequest(url: endpoint, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: String] = [
            "kind": kind, "text": text, "email": email,
            "version": Repo.version, "os": ProcessInfo.processInfo.operatingSystemVersionString, "model": macModel,
            "install": installID,
        ]
        if let details { body["details"] = details }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw AppError(msg ?? "Poruka nije poslata. Proverite internet vezu i pokušajte ponovo.")
        }
    }

    /// Readable Mac description: "Mac mini · Apple M4 (Mac16,10)". No serial number or hardware UUID.
    static var macModel: String {
        func sysctl(_ name: String) -> String {
            var size = 0
            sysctlbyname(name, nil, &size, nil, 0)
            var buf = [CChar](repeating: 0, count: max(size, 1))
            sysctlbyname(name, &buf, &size, nil, 0)
            return String(cString: buf)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPHardwareDataType", "-json"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        var name = ""
        if (try? p.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let items = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["SPHardwareDataType"] as? [[String: Any]]
            name = items?.first?["machine_name"] as? String ?? ""
        }
        return [name, sysctl("machdep.cpu.brand_string")].filter { !$0.isEmpty }.joined(separator: " · ") + " (\(sysctl("hw.model")))"
    }
}

extension CardReader {
    /// Which known applications answer on this card (status words only, no files are read).
    func diagnose() async -> [String] {
        let aids: [(String, [UInt8])] = [
            ("Lična karta (SERID)", [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x49, 0x44, 0x01]),
            ("Lična karta stranca (SERIF)", [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x49, 0x46, 0x01]),
            ("Dozvola za boravak (SERRP)", [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x52, 0x50, 0x01]),
            ("Sertifikati (PKCS#15)", [0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35]),
            ("Zdravstvena knjižica (RFZO)", [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x56, 0x53, 0x5A, 0x4B, 0x01]),
            ("Saobraćajna (EU VL)", [0xA0, 0x00, 0x00, 0x04, 0x56, 0x45, 0x56, 0x52, 0x2D, 0x30, 0x31]),
            ("Saobraćajna (A0..0151)", [0xA0, 0x00, 0x00, 0x01, 0x51, 0x00, 0x00]),
            ("Saobraćajna (A0..03)", [0xA0, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00]),
            ("Saobraćajna (A0..18)", [0xA0, 0x00, 0x00, 0x00, 0x18, 0x43, 0x4D, 0x00]),
        ]
        var out: [String] = []
        for (name, aid) in aids {
            let rsp = (try? await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x00, data: aid))) ?? []
            let sw = rsp.suffix(2).map { String(format: "%02X", $0) }.joined()
            out.append("\(name): \(sw.isEmpty ? "bez odgovora" : sw)")
        }
        return out
    }
}

extension CardMonitor {
    /// Technical description of the reader and the card for a report. No personal data.
    func diagnostics() async -> String {
        var lines = ["Čitač: \(readerName.isEmpty ? "nije pronađen" : readerName)"]
        switch state {
        case .noReader: lines.append("Stanje: nema čitača")
        case .waitingForCard: lines.append("Stanje: čeka karticu")
        case .unreadableCard: lines.append("Stanje: kartica ne odgovara")
        case .reading: lines.append("Stanje: čitanje u toku")
        case .read: lines.append("Stanje: pročitano (\(current?.kind.rawValue ?? "-"))")
        case .failed(let m): lines.append("Stanje: greška: \(m)")
        }
        if let atr = slotATR { lines.append("ATR: \(atr)") }
        if state != .noReader, let r = try? await withCard({ await $0.diagnose() }) { lines += r }
        lines.append("")
        lines.append(Self.systemReaders())
        if state == .noReader { lines.append(""); lines.append(Self.usbReaders()) }
        return lines.joined(separator: "\n")
    }

    /// Readers and reader drivers as macOS sees them (system_profiler), without the keychain part.
    nonisolated static func systemReaders() -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPSmartCardsDataType"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return "" }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        // Keep "Readers" and "Reader Drivers"; the keychain section can name card holders
        let keep = text.components(separatedBy: "\n").prefix { !$0.contains("SmartCard Drivers") && !$0.contains("Available SmartCards") }
        return keep.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension CardMonitor {
    /// USB devices that look like card readers (name, maker, vendor and product id), for a reader
    /// macOS does not recognize at all. Other USB devices are left out.
    nonisolated static func usbReaders() -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPUSBDataType", "SPUSBHostDataType", "-json"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        var found: [String] = []
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                let name = d["_name"] as? String ?? ""
                let maker = "\(d["manufacturer"] ?? d["USBDeviceKeyManufacturerName"] ?? "")"
                if name.range(of: "card|reader|ccid|smart|emv|scr|omnikey|identiv|gemalto|acs|hama|rocketek", options: [.regularExpression, .caseInsensitive]) != nil,
                   name.range(of: "SD ?card|SDXC|microSD", options: [.regularExpression, .caseInsensitive]) == nil, !maker.hasPrefix("Apple") {
                    let parts = [name, d["manufacturer"] ?? d["USBDeviceKeyManufacturerName"], d["vendor_id"] ?? d["USBDeviceKeyVendorID"],
                                 d["product_id"] ?? d["USBDeviceKeyProductID"]].compactMap { $0.map { "\($0)" } }
                    found.append("USB: " + parts.joined(separator: " | "))
                }
                d.values.forEach(walk)
            } else if let a = v as? [Any] { a.forEach(walk) }
        }
        if let json = try? JSONSerialization.jsonObject(with: data) { walk(json) }
        return found.isEmpty ? "USB: nijedan uređaj ne liči na čitač kartica" : found.joined(separator: "\n")
    }
}

/// What the form holds, kept while moving between screens; a report fills it from the reader screen.
@MainActor
final class ContactDraft: ObservableObject {
    static let shared = ContactDraft()
    @Published var text = ""
    @Published var report = false
}

struct ContactView: View {
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var draft = ContactDraft.shared
    @AppStorage("contactEmail") private var email = ""
    @State private var attach = true
    @State private var sending = false
    @State private var result: Result<Void, Error>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t(draft.report ? "Izveštaj o čitaču ili kartici" : "Predlog ili poruka")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t(draft.report
                           ? "Čitač ili kartica nisu prepoznati. Pošaljite izveštaj sa tehničkim podacima i dodaćemo podršku u sledećoj verziji. Podaci sa kartice (ime, JMBG, adresa) se ne šalju."
                           : "Šta biste želeli da aplikacija još radi? Ova forma je pre svega za predloge i nove mogućnosti. Pišite i kada nešto ne radi kako treba."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                TextEditor(text: $draft.text)
                    .font(.body).scrollContentBackground(.hidden).padding(8)
                    .frame(minHeight: 200)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.3)))
                    .overlay(alignment: .topLeading) {
                        if draft.text.isEmpty {
                            Text(t(draft.report ? "Npr. Kupio sam čitač XY, a kartica se ne čita." : "Npr. Voleo bih da aplikacija pravi i ugovor o poklonu."))
                                .foregroundStyle(.tertiary).padding(.horizontal, 13).padding(.vertical, 8).allowsHitTesting(false)
                        }
                    }
                HStack(spacing: 10) {
                    Text(t("Email za odgovor")).foregroundStyle(.secondary)
                    TextField(t("nije obavezno"), text: $email).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                        .help(t("Upišite adresu ako želite odgovor. Ne koristi se ni za šta drugo."))
                }
                Toggle(t("Priloži tehničke podatke (verzija, macOS, čitač i odgovor kartice, bez ličnih podataka)"), isOn: $attach)
                    .toggleStyle(.checkbox)
                Text(t("Oznaka ove instalacije: \(Support.installID). Šalje se uz svaku poruku, da bismo znali da više poruka stiže sa istog uređaja."))
                    .font(.caption).foregroundStyle(.tertiary).textSelection(.enabled)
                HStack(spacing: 10) {
                    Button { Task { await send() } } label: { Label(t("Pošalji"), systemImage: "paperplane") }
                        .buttonStyle(SoftButtonStyle(prominent: true))
                        .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                        .help(t("Šalje poruku autoru aplikacije, sa verzijom aplikacije i modelom Mac-a."))
                    if sending { ProgressView().controlSize(.small) }
                    if draft.report {
                        Button(t("Obična poruka")) { draft.report = false }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                switch result {
                case .success?:
                    Label(t("Poslato. Hvala! Odgovor stiže na email, ako ste ga ostavili."), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failure(let e)?:
                    Label(t(e.localizedDescription), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                case nil: EmptyView()
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func send() async {
        sending = true; result = nil
        defer { sending = false }
        let details = attach ? await monitor.diagnostics() : nil
        do {
            try await Support.send(kind: draft.report ? "report" : "message", text: draft.text, email: email.trimmingCharacters(in: .whitespaces), details: details)
            result = .success(()); draft.text = ""; draft.report = false
        } catch {
            result = .failure(error)
        }
    }
}
