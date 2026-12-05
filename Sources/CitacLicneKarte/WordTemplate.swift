import SwiftUI
import UniformTypeIdentifiers

/// A firm's own Word document with marks such as {{ime}} or {{jmbg}}: the app fills them with
/// the data of a read card and saves a new .docx. The template itself is never changed.
enum WordTemplate {
    /// Marks the app knows, in the order shown on screen: every ID card field, every vehicle field, today's date.
    static let fields = AutoType.allFields + AutoType.vehicleFields + ["Danas"]

    /// "Datum rođenja" -> "datum_rodjenja": lowercase, no diacritics, "_" for spaces. The same
    /// rule applies to the mark in the document, so {{Datum rođenja}} works as well.
    static func key(_ s: String) -> String {
        let folded = s.replacingOccurrences(of: "đ", with: "dj").replacingOccurrences(of: "Đ", with: "dj")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "sr_Latn"))
            .lowercased()
        return folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
    }

    /// Person marks come from the ID card, vehicle marks from the saobraćajna: one document can use both.
    static func values(_ doc: CardDocument?, vehicle: CardDocument? = nil, today: Date = Date()) -> [String: String] {
        var v: [String: String] = [:]
        if let doc { for f in AutoType.allFields { v[key(f)] = AutoType.values(doc, fields: [f])[0] } }
        if let vehicle { for f in AutoType.vehicleFields { v[key(f)] = AutoType.values(vehicle, fields: [f])[0] } }
        v[key("Danas")] = String(ContractText.date(today).dropLast())
        return v
    }

    /// Replaces the marks in one Word XML part. Word often splits "{{ime}}" over several runs
    /// ("{{" in one, "ime}}" in another); the match then contains closing and opening run tags,
    /// which come in pairs, so replacing the whole match keeps the XML valid.
    static func fill(xml: String, values: [String: String], unknown: inout Set<String>) -> String {
        let tag = "(?:<[^>]+>)*"
        let re = try! NSRegularExpression(pattern: "\\{\(tag)\\{((?:[^{}<]|<[^>]+>)*?)\\}\(tag)\\}")
        let ns = xml as NSString
        var out = "", last = 0
        for m in re.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let inner = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            if let value = values[key(inner)] {
                out += escape(value)
            } else {
                unknown.insert(inner.trimmingCharacters(in: .whitespaces))
                out += ns.substring(with: m.range)
            }
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Fills the template into a new .docx at `output`. Returns the marks the app did not know.
    static func make(template: URL, output: URL, values: [String: String]) throws -> Set<String> {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("citac-word-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: work) }
        try run("/usr/bin/unzip", ["-q", template.path, "-d", work.path])
        let word = work.appendingPathComponent("word")
        guard let parts = try? fm.contentsOfDirectory(atPath: word.path), parts.contains("document.xml") else {
            throw AppError("Ovo nije Word dokument (.docx).")
        }
        var unknown = Set<String>()
        for p in parts where p == "document.xml" || (p.hasPrefix("header") || p.hasPrefix("footer")) && p.hasSuffix(".xml") {
            let url = word.appendingPathComponent(p)
            let xml = try String(contentsOf: url, encoding: .utf8)
            try fill(xml: xml, values: values, unknown: &unknown).write(to: url, atomically: true, encoding: .utf8)
        }
        try? fm.removeItem(at: output)
        try run("/usr/bin/zip", ["-q", "-r", "-X", output.path, "."], in: work)
        return unknown
    }

    private static func run(_ tool: String, _ args: [String], in dir: URL? = nil) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.currentDirectoryURL = dir
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AppError("Word dokument nije mogao da se otvori ili sačuva.") }
    }
}

// MARK: - Screen part

/// Under the built-in forms: the firm's own Word templates, remembered for next time.
struct OwnTemplates: View {
    @EnvironmentObject var monitor: CardMonitor
    @AppStorage("ownTemplates") private var saved = ""
    @State private var message: (String, Bool)?
    @State private var showMarks = false

    private var paths: [String] { saved.split(separator: "\n").map(String.init).filter { FileManager.default.fileExists(atPath: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(t("Vaš Word šablon")).font(.headline)
                Spacer()
                Button(t("Dodaj šablon…")) { add() }.buttonStyle(SoftButtonStyle(prominent: false)).fixedSize()
                    .help(t("Izaberite Word dokument (.docx) sa oznakama kao {{ime}} ili {{jmbg}}."))
            }
            Text(t("Napišite dokument u Word-u kako vam odgovara, a na mesta za podatke stavite oznake u dvostrukim vitičastim zagradama, na primer {{ime}}, {{prezime}}, {{jmbg}} ili {{registarska_oznaka}}. Aplikacija napravi nov popunjen dokument; vaš šablon ostaje nepromenjen. Podaci o osobi dolaze sa poslednje očitane lične karte, a podaci o vozilu sa poslednje očitane saobraćajne."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(t(showMarks ? "Sakrij oznake" : "Prikaži sve oznake")) { showMarks.toggle() }.buttonStyle(.plain).foregroundStyle(Color.brand).font(.callout)
            if showMarks {
                Text(WordTemplate.fields.map { "{{\(WordTemplate.key($0))}}  \(t($0))" }.joined(separator: "\n"))
                    .font(.callout.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            ForEach(paths, id: \.self) { path in
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext").foregroundStyle(Color.brand)
                    Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(t("Popuni")) { fill(path) }
                        .buttonStyle(SoftButtonStyle(prominent: true)).fixedSize()
                        .disabled(person == nil && vehicle == nil)
                        .help(t(person == nil && vehicle == nil ? "Prvo ubacite ličnu kartu ili saobraćajnu." : "Popunjava šablon podacima sa očitanih kartica i čuva nov dokument."))
                    Button { saved = paths.filter { $0 != path }.joined(separator: "\n") } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).help(t("Uklanja šablon sa spiska (fajl ostaje gde jeste)."))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
            if let (text, ok) = message {
                Label(t(text), systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(ok ? .green : .orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).stroke(.separator))
    }

    /// The latest card of each sort: the one in the reader, otherwise the newest in the read list.
    private func latest(vehicle: Bool) -> CardDocument? {
        ([monitor.current].compactMap { $0 } + monitor.history).first { ($0.kind == .vehicle) == vehicle }
    }
    private var person: CardDocument? { latest(vehicle: false) }
    private var vehicle: CardDocument? { latest(vehicle: true) }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "docx")].compactMap { $0 }
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        saved = (paths + panel.urls.map(\.path).filter { !paths.contains($0) }).joined(separator: "\n")
    }

    private func fill(_ path: String) {
        guard person != nil || vehicle != nil else { return }
        let template = URL(fileURLWithPath: path)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "docx")].compactMap { $0 }
        panel.nameFieldStringValue = template.deletingPathExtension().lastPathComponent + " - " + t((person ?? vehicle)!.fullName) + ".docx"
        panel.directoryURL = template.deletingLastPathComponent()
        guard panel.runModal() == .OK, let out = panel.url else { return }
        guard out.standardizedFileURL != template.standardizedFileURL else {
            message = ("Izaberite drugo ime: šablon se ne menja.", false); return
        }
        do {
            let values = WordTemplate.values(person, vehicle: vehicle).mapValues { t($0) }
            let unknown = try WordTemplate.make(template: template, output: out, values: values)
            message = unknown.isEmpty ? ("Sačuvano: \(out.lastPathComponent)", true)
                                      : ("Sačuvano, ali ove oznake aplikacija ne zna: \(unknown.sorted().map { "{{\($0)}}" }.joined(separator: ", ")).", false)
            NSWorkspace.shared.open(out)
        } catch {
            message = (error.localizedDescription, false)
        }
    }
}
