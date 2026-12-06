import SwiftUI
import Charts
import CryptoKit

// MARK: - Model and storage

/// A person entered with "Upiši člana" (gyms, clubs, libraries). The JMBG itself is never stored:
/// a hash of it recognizes the same person on the next visit.
struct Member: Codable, Identifiable, Hashable {
    var id = UUID()
    let key: String
    var givenName: String
    var surname: String
    var gender: String
    var birthDate: String
    var birthPlace: String
    var address: String
    var created: Date
    var visits: [Date]
    var hasPhoto = false
    /// Membership fee paid through this day (start of day); nil when the club does not track fees.
    var paidUntil: Date?

    var fullName: String { "\(givenName) \(surname)" }
    var lastVisit: Date { visits.last ?? created }
    var visitCount: Int { visits.count }
    var city: String { address.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces).capitalized ?? "" }
    /// Age in whole years, -1 when the birth date is unknown (sorts first).
    var age: Int {
        let p = birthDate.split(separator: ".").compactMap { Int($0) }
        guard p.count >= 3, let born = Calendar.current.date(from: DateComponents(year: p[2], month: p[1], day: p[0])) else { return -1 }
        return Calendar.current.dateComponents([.year], from: born, to: Date()).year ?? -1
    }

    /// Sort key for the table (Date? is not Comparable): members without a fee first.
    var paidSort: Date { paidUntil ?? .distantPast }

    enum Fee { case none, valid, soon, expired }
    /// Expires within 7 days counts as "soon", so the desk can remind the member.
    var fee: Fee {
        guard let p = paidUntil else { return .none }
        let today = Calendar.current.startOfDay(for: Date())
        if p < today { return .expired }
        return p < today.addingTimeInterval(7 * 86400) ? .soon : .valid
    }
    var feeText: String {
        guard let p = paidUntil else { return "Članarina nije uneta" }
        return fee == .expired ? "Članarina istekla \(ContractText.date(p))" : "Članarina važi do \(ContractText.date(p))"
    }
    var feeColor: Color {
        switch fee { case .none: .secondary; case .valid: .green; case .soon: .orange; case .expired: .red }
    }

    func matches(_ q: String) -> Bool {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let hay = t([givenName, surname, gender, birthDate, birthPlace, address].joined(separator: " "))
        return q.split(separator: " ").allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// "Muški" / "Ženski" from whatever the card says (M, Ž, Muško, Мушки…).
    static func gender(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespaces).uppercased().first {
        case "M", "М": "Muški"
        case "Ž", "Ж", "Z", "F": "Ženski"
        default: raw
        }
    }
}

@MainActor
final class MemberStore: ObservableObject {
    /// --demo: invented members in a temporary folder (screenshots), never the real registry.
    static let shared: MemberStore = CommandLine.arguments.contains("--demo") ? demo() : MemberStore(dir: HistoryStore.dir)

    private static func demo() -> MemberStore {
        let s = MemberStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("citac-demo-\(UUID().uuidString)"))
        let names = [("Ana", "Jović", "Ž", 1996), ("Marko", "Ilić", "M", 1988), ("Jelena", "Pavlović", "Ž", 2001), ("Nikola", "Stanić", "M", 1979),
                     ("Milica", "Đorđević", "Ž", 1992), ("Stefan", "Kostić", "M", 2005), ("Ivana", "Lukić", "Ž", 1970), ("Luka", "Popović", "M", 1999),
                     ("Teodora", "Marić", "Ž", 1985), ("Vuk", "Nikolić", "M", 1963), ("Sara", "Babić", "Ž", 2008), ("Filip", "Ristić", "M", 1994)]
        let now = Date()
        for (i, n) in names.enumerated() {
            let doc = CardDocument(kind: .id, givenName: n.0, surname: n.1, personalNumber: "01019\(90 + i)7100\(i)", photo: nil, expiry: "",
                                   groups: [FieldGroup(title: "Podaci o građaninu", fields: [
                                       Field(label: "Pol", value: n.2), Field(label: "Datum rođenja", value: "15.0\(i % 9 + 1).\(n.3)."),
                                       Field(label: "Prebivalište", value: ["BEOGRAD, VRAČAR", "NOVI SAD", "NIŠ", "BEOGRAD, ZEMUN"][i % 4])])])
            for v in 0..<(3 + i * 7 % 17) {   // visits spread over the last 40 days
                s.register(doc, at: now.addingTimeInterval(-Double((v * 5 + i * 3) % 40) * 86400 - Double(i * 3600)))
            }
        }
        // Fees for the screenshots: valid, expiring soon, expired, none
        for (i, m) in s.members.enumerated() where i % 4 != 3 {
            s.setPaidUntil(m.id, now.addingTimeInterval(Double([20, 3, -6][i % 4 == 0 ? 0 : i % 4]) * 86400))
        }
        return s
    }
    /// Visits closer than this count once (the button pressed twice, the card read again).
    static let sameVisit: TimeInterval = 30 * 60

    @Published private(set) var members: [Member] = []
    private let dir: URL
    private var file: URL { dir.appendingPathComponent("korisnici.json") }
    private var photos: URL { dir.appendingPathComponent("korisnici-slike", isDirectory: true) }
    private let cache = NSCache<NSUUID, NSImage>()

    init(dir: URL) {
        self.dir = dir
        if let data = try? Data(contentsOf: file), let list = try? Self.decoder.decode([Member].self, from: data) { members = list }
    }

    nonisolated static func key(_ doc: CardDocument) -> String {
        SHA256.hash(data: Data(("korisnik:" + doc.personalNumber).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func find(_ doc: CardDocument) -> Member? {
        let k = Self.key(doc)
        return members.first { $0.key == k }
    }

    enum Outcome { case new, visit, alreadyToday }

    /// New person: saved with the first visit. Known person: a visit is added (once per half hour)
    /// and the data is refreshed from the card, which may be a newer one.
    @discardableResult
    func register(_ doc: CardDocument, at now: Date = Date()) -> (Member, Outcome) {
        let fields = (doc.givenName, doc.surname, Member.gender(doc.field("Pol")), doc.field("Datum rođenja"),
                      doc.field("Mesto rođenja"), doc.field("Prebivalište"))
        var outcome = Outcome.new
        var m: Member
        if let i = members.firstIndex(where: { $0.key == Self.key(doc) }) {
            m = members[i]
            if m.visits.contains(where: { abs(now.timeIntervalSince($0)) < Self.sameVisit }) { outcome = .alreadyToday }
            else { m.visits.append(now); m.visits.sort(); outcome = .visit }
            members.remove(at: i)
        } else {
            m = Member(key: Self.key(doc), givenName: "", surname: "", gender: "", birthDate: "", birthPlace: "", address: "",
                       created: now, visits: [now])
        }
        (m.givenName, m.surname, m.gender, m.birthDate, m.birthPlace, m.address) = fields
        if let p = doc.photo {
            try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? p.write(to: photoURL(m), options: .atomic)
            cache.removeObject(forKey: m.id as NSUUID)
            m.hasPhoto = true
        }
        members.append(m)
        save()
        if outcome != .alreadyToday { ProcessingLog.add(outcome == .new ? "Upisan član" : "Dolazak člana", doc) }
        return (m, outcome)
    }

    /// Paid through the given day; nil removes the fee.
    func setPaidUntil(_ id: Member.ID, _ day: Date?) {
        guard let i = members.firstIndex(where: { $0.id == id }) else { return }
        members[i].paidUntil = day.map { Calendar.current.startOfDay(for: $0) }
        save()
    }

    /// Extends from the day after the current end (or from today, when expired or never paid):
    /// paid on 05.12. for one month means through 04.01.
    func extend(_ id: Member.ID, months: Int, today now: Date = Date()) {
        guard let m = members.first(where: { $0.id == id }) else { return }
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let from = max(m.paidUntil.flatMap { cal.date(byAdding: .day, value: 1, to: $0) } ?? today, today)
        let end = cal.date(byAdding: .day, value: -1, to: cal.date(byAdding: .month, value: months, to: from)!)!
        setPaidUntil(id, end)
    }

    // MARK: Export

    /// Members as an Excel table (";" and BOM, like the list of read documents).
    nonisolated static func csv(_ list: [Member]) -> Data {
        CSV.table([["Ime", "Prezime", "Pol", "Datum rođenja", "Godine", "Mesto rođenja", "Prebivalište", "Upisan",
                    "Članarina do", "Dolazaka", "Poslednji dolazak"]] + list.map { m in
            [m.givenName, m.surname, m.gender, m.birthDate, m.age >= 0 ? "\(m.age)" : "", m.birthPlace, m.address,
             CSV.time(m.created), m.paidUntil.map(ContractText.date) ?? "", "\(m.visitCount)", CSV.time(m.lastVisit)]
        })
    }

    /// Every visit of the given members, newest first.
    nonisolated static func visitsCSV(_ list: [Member]) -> Data {
        let rows = list.flatMap { m in m.visits.map { (m, $0) } }.sorted { $0.1 > $1.1 }
        return CSV.table([["Ime i prezime", "Dolazak"]] + rows.map { [$0.0.fullName, CSV.time($0.1)] })
    }

    func delete(_ m: Member) {
        ProcessingLog.add("Obrisan član", who: m.givenName + (m.surname.first.map { " \($0)." } ?? ""))
        members.removeAll { $0.id == m.id }
        try? FileManager.default.removeItem(at: photoURL(m))
        cache.removeObject(forKey: m.id as NSUUID)
        save()
    }

    func photo(_ m: Member) -> NSImage? {
        guard m.hasPhoto else { return nil }
        if let img = cache.object(forKey: m.id as NSUUID) { return img }
        guard let img = NSImage(contentsOf: photoURL(m)) else { return nil }
        cache.setObject(img, forKey: m.id as NSUUID)
        return img
    }

    private func photoURL(_ m: Member) -> URL { photos.appendingPathComponent(m.id.uuidString + ".jpg") }

    private func save() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? Self.encoder.encode(members) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

// MARK: - Card in the reader

/// Top of "Evidencija članova": the card in the reader, whether the person is a member, one button.
/// A member's visit is recorded by itself when the card is read while this screen is open;
/// a new person is entered only with the button (entering needs their consent).
struct ReaderMember: View {
    @ObservedObject private var store = MemberStore.shared
    @EnvironmentObject var monitor: CardMonitor
    @Binding var selection: Member.ID?
    @State private var result: String?

    var body: some View {
        Panel {
            HStack(spacing: 14) {
                if let doc = monitor.current, doc.kind != .vehicle { card(doc) } else { empty }
            }
            .padding(14)
        }
        .onChangeOf(monitor.current?.id) { _, _ in
            result = nil
            // A new read while this screen is open: a known member's visit is recorded at once
            if let doc = monitor.current, doc.kind != .vehicle, let m = store.find(doc) {
                enter(doc)
                if m.fee == .expired { NSSound.beep() }   // heard at the desk without looking
            }
        }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.text.rectangle").font(.title2).foregroundStyle(.secondary).frame(width: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(t(isReading ? "Čitam karticu…" : "Ubacite ličnu kartu")).font(.headline)
                Text(t("Dolazak člana se beleži sam čim se kartica očita. Novu osobu upisujete dugmetom."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func card(_ doc: CardDocument) -> some View {
        let known = store.find(doc)
        return Group {
            Group {
                if let p = doc.photo, let img = NSImage(data: p) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                else { Image(systemName: "person.fill").font(.title).foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .frame(width: 48, height: 64).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(t(inReader ? "Kartica u čitaču" : "Poslednja očitana kartica")).font(.caption).foregroundStyle(.secondary)
                Text(t(doc.fullName)).font(.headline)
                Text(t(result ?? (known.map { "Član od \(ContractText.date($0.created)) · dolazaka: \($0.visitCount) · poslednji \(ReaderMember.when($0.lastVisit))" }
                                  ?? "Nova osoba: još nije član.")))
                    .font(.callout).foregroundStyle(known == nil && result == nil ? Color.brand : .secondary)
                if let k = known, k.paidUntil != nil {
                    Text(t(k.feeText)).font(.callout.weight(.semibold)).foregroundStyle(k.feeColor)
                }
            }
            Spacer()
            if let k = known { FeeMenu(member: k) }
            Button { enter(doc) } label: {
                Label(t(known == nil ? "Upiši člana" : "Zabeleži dolazak"), systemImage: known == nil ? "person.crop.circle.badge.plus" : "checkmark.circle")
            }
            .buttonStyle(SoftButtonStyle(prominent: known == nil)).fixedSize()
            .help(t(known == nil ? "Upisuje osobu u evidenciju članova, sa prvim dolaskom." : "Beleži dolazak ovog člana. Dva dolaska u roku od pola sata računaju se kao jedan."))
        }
    }

    private var inReader: Bool { if case .read = monitor.state { true } else { false } }
    private var isReading: Bool { if case .reading = monitor.state { true } else { false } }

    private func enter(_ doc: CardDocument) {
        let (m, outcome) = store.register(doc)
        selection = m.id
        result = switch outcome {
        case .new: "Upisan nov član: \(m.fullName)."
        case .visit: "Zabeležen dolazak br. \(m.visitCount)."
        case .alreadyToday: "Dolazak je već zabeležen pre manje od pola sata."
        }
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(ContractText.date(d)) u \(f.string(from: d))"
    }
}

// MARK: - Screen

struct MembersView: View {
    @ObservedObject private var store = MemberStore.shared
    @State private var query = ""
    @State private var gender = "Svi"
    @State private var period = "Svi"
    @State private var feeFilter = "Svi"
    @State private var selection: Member.ID?
    @State private var sort = [KeyPathComparator(\Member.lastVisit, order: .reverse)]
    @State private var confirmDelete: Member?

    private static let periods = ["Svi", "Danas", "Ove nedelje", "Ovog meseca", "Bez dolaska 30+ dana"]
    private static let fees = ["Svi", "Važi", "Ističe za 7 dana", "Istekla", "Nije uneta"]

    private var shown: [Member] {
        let cal = Calendar.current, now = Date()
        return store.members.filter { m in
            guard m.matches(query), gender == "Svi" || m.gender == gender else { return false }
            switch feeFilter {
            case "Važi": guard m.fee == .valid || m.fee == .soon else { return false }
            case "Ističe za 7 dana": guard m.fee == .soon else { return false }
            case "Istekla": guard m.fee == .expired else { return false }
            case "Nije uneta": guard m.fee == .none else { return false }
            default: break
            }
            switch period {
            case "Danas": return m.visits.contains { cal.isDateInToday($0) }
            case "Ove nedelje": return m.visits.contains { cal.isDate($0, equalTo: now, toGranularity: .weekOfYear) }
            case "Ovog meseca": return m.visits.contains { cal.isDate($0, equalTo: now, toGranularity: .month) }
            case "Bez dolaska 30+ dana": return now.timeIntervalSince(m.lastVisit) > 30 * 86400
            default: return true
            }
        }.sorted(using: sort)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(t("Evidencija članova")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                        Spacer()
                        if !store.members.isEmpty {
                    Menu(t("Izvezi")) {
                        Button(t("Članovi (Excel, CSV)…")) { _ = Output.save(MemberStore.csv(shown), name: "clanovi", type: "csv") }
                        Button(t("Svi dolasci (Excel, CSV)…")) { _ = Output.save(MemberStore.visitsCSV(shown), name: "dolasci", type: "csv") }
                    }
                    .fixedSize()
                    .help(t("Izvozi članove koji su sada u tabeli (posle pretrage i filtera) u tabelu za Excel."))
                        }
                    }
                    Text(t("Za teretane, klubove i biblioteke. Novu osobu upišite jednim klikom, a svaki sledeći put dolazak se beleži sam čim se kartica očita. Podaci se čuvaju samo na ovom Mac-u, a JMBG se ne čuva."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ReaderMember(selection: $selection)
                if !store.members.isEmpty {
                    stats
                    charts
                    filters
                    table
                    if let id = selection, let m = store.members.first(where: { $0.id == id }) { detail(m) }
                }
            }
            .padding(28).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        .confirmationDialog(t("Obrisati člana iz evidencije?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(t("Obriši"), role: .destructive) { if let m = confirmDelete { store.delete(m); selection = nil } }
        } message: {
            Text(t("Brišu se podaci, fotografija i svi dolasci ove osobe. Ovo ne može da se vrati."))
        }
    }

    // MARK: Statistics

    private var stats: some View {
        let cal = Calendar.current, now = Date(), all = store.members
        let visits = all.flatMap(\.visits)
        let ages = all.map(\.age).filter { $0 >= 0 }
        let men = all.filter { $0.gender == "Muški" }.count, women = all.filter { $0.gender == "Ženski" }.count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            tile("\(all.count)", "članova ukupno")
            tile("\(all.filter { cal.isDate($0.created, equalTo: now, toGranularity: .month) }.count)", "novih ovog meseca")
            tile("\(visits.filter { cal.isDateInToday($0) }.count)", "dolazaka danas")
            tile("\(visits.filter { cal.isDate($0, equalTo: now, toGranularity: .weekOfYear) }.count)", "dolazaka ove nedelje")
            tile("\(men) / \(women)", "muških / ženskih")
            tile(ages.isEmpty ? "–" : "\(ages.reduce(0, +) / ages.count)", "prosečna starost")
            tile("\(all.filter { $0.fee == .expired }.count)", "istekla članarina")
            tile("\(all.filter { $0.fee == .soon }.count)", "članarina ističe za 7 dana")
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .semibold).monospacedDigit())
            Text(t(label)).font(.caption).foregroundStyle(.secondary)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private struct Bin: Identifiable { let id: String; let label: String; let count: Int }

    /// Visits per day for the last 30 days, and members by age group. One series each, one color, no legend.
    private var charts: some View {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        let visits = store.members.flatMap(\.visits)
        let days: [(day: Date, count: Int)] = (0..<30).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: today)!
            return (day, visits.filter { cal.isDate($0, inSameDayAs: day) }.count)
        }
        let groups = [("do 18", 0..<18), ("18–25", 18..<26), ("26–35", 26..<36), ("36–50", 36..<51), ("51–65", 51..<66), ("66+", 66..<200)]
        let ages: [Bin] = groups.map { g in Bin(id: g.0, label: g.0, count: store.members.filter { g.1.contains($0.age) }.count) }
        return HStack(alignment: .top, spacing: 16) {
            dayChart(days)
            chart("Članovi po starosti", ages, labelEvery: 1).frame(maxWidth: 340)
        }
    }

    /// Dates on the x axis: Charts places the labels so the first and last ones are not cut.
    private func dayChart(_ days: [(day: Date, count: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("Dolasci po danima, poslednjih 30 dana")).font(.headline)
            Chart(days, id: \.day) { d in
                BarMark(x: .value("Dan", d.day, unit: .day), y: .value("Broj", d.count))
                    .foregroundStyle(Color.brand.gradient)
                    .cornerRadius(3)
                    .accessibilityLabel(ContractText.date(d.day)).accessibilityValue("\(d.count)")
            }
            // Weekly labels, away from both edges so none is cut
            .chartXAxis { AxisMarks(values: [2, 9, 16, 23].map { days[$0].day }) { _ in AxisValueLabel(format: .dateTime.day().month(.twoDigits)).font(.caption2) } }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(.quaternary); AxisValueLabel() } }
            .frame(height: 150)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private func chart(_ title: String, _ bins: [Bin], labelEvery: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(title)).font(.headline)
            Chart(bins) { b in
                BarMark(x: .value("Period", b.label), y: .value("Broj", b.count))
                    .foregroundStyle(Color.brand.gradient)
                    .cornerRadius(3)
                    .accessibilityLabel(b.label).accessibilityValue("\(b.count)")
            }
            .chartXAxis {
                AxisMarks(values: bins.enumerated().filter { (bins.count - 1 - $0.offset) % labelEvery == 0 }.map(\.element.label)) { _ in
                    AxisValueLabel().font(.caption2)
                }
            }
            .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(.quaternary); AxisValueLabel() } }
            .frame(height: 150)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    // MARK: Search and table

    private var filters: some View {
        HStack(spacing: 10) {
            TextField(t("Pretraga"), text: $query).textFieldStyle(.roundedBorder).frame(minWidth: 150, maxWidth: 260)
                .help(t("Traži po imenu, prezimenu, polu, datumu i mestu rođenja i adresi. Više reči sužava pretragu."))
            Picker(t("Pol"), selection: $gender) { ForEach(["Svi", "Muški", "Ženski"], id: \.self) { Text(t($0)).tag($0) } }
                .fixedSize()
            Picker(t("Dolazak"), selection: $period) { ForEach(Self.periods, id: \.self) { Text(t($0)).tag($0) } }
                .fixedSize()
            Picker(t("Članarina"), selection: $feeFilter) { ForEach(Self.fees, id: \.self) { Text(t($0)).tag($0) } }
                .fixedSize()
            Spacer()
            Text(t("\(shown.count) od \(store.members.count)")).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var table: some View {
        Table(shown, selection: $selection, sortOrder: $sort) {
            TableColumn("") { m in
                Group {
                    if let img = store.photo(m) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                    else { Image(systemName: "person.fill").foregroundStyle(.tertiary) }
                }
                .frame(width: 24, height: 30).clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .width(30)
            TableColumn(t("Ime i prezime"), value: \.surname) { m in Text(t(m.fullName)) }.width(min: 110, ideal: 160)
            TableColumn(t("Pol"), value: \.gender) { m in Text(t(m.gender)) }.width(55)
            TableColumn(t("Godine"), value: \.age) { m in Text(m.age >= 0 ? "\(m.age)" : "") }.width(50)
            TableColumn(t("Mesto"), value: \.address) { m in Text(t(m.city)) }.width(min: 70, ideal: 100)
            TableColumn(t("Članarina do"), value: \.paidSort) { m in
                Text(m.paidUntil.map(ContractText.date) ?? "").foregroundStyle(m.feeColor)
            }
            .width(90)
            TableColumn(t("Poslednji dolazak"), value: \.lastVisit) { m in Text(Self.short(m.lastVisit)) }.width(115)
            TableColumn(t("Dolasci"), value: \.visitCount) { m in Text("\(m.visitCount)").monospacedDigit() }.width(62)
        }
        .frame(height: 340)
        .contextMenu(forSelectionType: Member.ID.self) { ids in
            if let id = ids.first, let m = store.members.first(where: { $0.id == id }) {
                Button(t("Obriši člana…"), role: .destructive) { confirmDelete = m }
            }
        }
    }

    /// "04.12.2026. 22:58" for the table.
    private static func short(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(ContractText.date(d)) \(f.string(from: d))"
    }

    // MARK: Selected member

    private func detail(_ m: Member) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Group {
                if let img = store.photo(m) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                else { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .frame(width: 96, height: 128).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 6) {
                Text(t(m.fullName)).font(.title3.weight(.semibold))
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Pol", m.gender); row("Datum rođenja", m.birthDate); row("Mesto rođenja", m.birthPlace)
                    row("Prebivalište", m.address); row("Upisan", ReaderMember.when(m.created))
                }
                .font(.callout)
                HStack(spacing: 10) {
                    Text(t(m.feeText)).font(.callout.weight(.semibold)).foregroundStyle(m.feeColor)
                    FeeMenu(member: m)
                }
                .padding(.top, 2)
                Button(t("Obriši člana…"), role: .destructive) { confirmDelete = m }
                    .buttonStyle(.plain).foregroundStyle(.red).font(.callout).padding(.top, 4)
                    .help(t("Briše podatke, fotografiju i dolaske ove osobe sa ovog Mac-a."))
            }
            Spacer()
            VStack(alignment: .leading, spacing: 4) {
                Text(t("Svi dolasci (\(m.visitCount))")).font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(m.visits.reversed(), id: \.self) { d in Text(ReaderMember.when(d)).font(.callout.monospacedDigit()) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 200, height: 128)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(t(label)).foregroundStyle(.secondary)
            Text(t(value.isEmpty ? "–" : value)).textSelection(.enabled)
        }
    }
}

// MARK: - Membership fee

/// "Članarina" menu: extend by the usual periods, pick a date, or remove.
struct FeeMenu: View {
    let member: Member
    @ObservedObject private var store = MemberStore.shared
    @State private var picking = false
    @State private var day = Date()

    var body: some View {
        Menu(t("Članarina")) {
            Button(t("Plaćeno za 1 mesec")) { store.extend(member.id, months: 1) }
            Button(t("Plaćeno za 3 meseca")) { store.extend(member.id, months: 3) }
            Button(t("Plaćeno za 6 meseci")) { store.extend(member.id, months: 6) }
            Button(t("Plaćeno za 12 meseci")) { store.extend(member.id, months: 12) }
            Divider()
            Button(t("Važi do datuma…")) { day = member.paidUntil ?? Date(); picking = true }
            if member.paidUntil != nil { Button(t("Ukloni članarinu"), role: .destructive) { store.setPaidUntil(member.id, nil) } }
        }
        .fixedSize()
        .help(t("Produžava članarinu od dana posle trenutnog isteka, ili od danas ako je istekla."))
        .popover(isPresented: $picking) {
            VStack(alignment: .leading, spacing: 10) {
                Text(t("Članarina važi do")).font(.headline)
                DatePicker("", selection: $day, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
                HStack {
                    Spacer()
                    Button(t("Otkaži")) { picking = false }
                    Button(t("Sačuvaj")) { store.setPaidUntil(member.id, day); picking = false }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
    }
}
