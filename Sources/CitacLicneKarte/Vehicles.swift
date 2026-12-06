import SwiftUI
import UserNotifications

// MARK: - Registration reminder

/// When the registration expires is written on the sticker and the registration certificate, not on the chip.
/// The owner types it once per vehicle; macOS reminds 30 and 7 days before and on the day, also with the app closed.
/// Kept by VIN (the plate when the card has none), so the evidencija vozila shows the same date.
@MainActor
final class RegistrationReminders: ObservableObject {
    static let shared = RegistrationReminders()
    private static let key = "registrationUntil"
    static let days = [30, 7, 0]

    @Published private(set) var dates: [String: Date]

    private init() {
        dates = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Double] ?? [:]).mapValues { Date(timeIntervalSince1970: $0) }
    }

    nonisolated static func id(_ doc: CardDocument) -> String {
        let vin = doc.value("Broj šasije")
        return vin.isEmpty ? doc.value("Registarska oznaka") : vin
    }

    func date(_ id: String) -> Date? { dates[id] }

    /// Saves the date (nil removes it) and schedules the notifications. Returns a message when macOS refuses them.
    func set(_ id: String, until: Date?, label: String) async -> String? {
        dates[id] = until
        UserDefaults.standard.set(dates.mapValues(\.timeIntervalSince1970), forKey: Self.key)
        guard Bundle.main.bundleIdentifier != nil else { return nil }   // debug builds have no notification center
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: Self.days.map { "registration-\(id)-\($0)" })
        guard let until else { return nil }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            return "Datum je sačuvan, ali obaveštenja su isključena. Uključite ih u System Settings › Notifications › eIsprava."
        }
        for days in Self.days {
            guard let day = Calendar.current.date(byAdding: .day, value: -days, to: until), day > Date() else { continue }
            var when = Calendar.current.dateComponents([.year, .month, .day], from: day)
            when.hour = 10
            let content = UNMutableNotificationContent()
            content.title = t(days == 0 ? "Registracija vozila ističe danas" : "Registracija vozila ističe za \(days) dana")
            content.body = t("\(label): registracija važi do \(ContractText.date(until)). Tehnički pregled, polisu i produženje registracije možete uraditi do 30 dana pre isteka.")
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "registration-\(id)-\(days)", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
        return nil
    }

    nonisolated static func daysLeft(_ d: Date, from now: Date = Date()) -> Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: d)).day ?? 0
    }

    /// "Registracija važi do 12.05.2027. (još 158 dana)" and its color.
    nonisolated static func status(_ d: Date) -> (String, Color) {
        let n = daysLeft(d)
        if n < 0 { return ("Registracija je istekla \(ContractText.date(d))", .red) }
        if n == 0 { return ("Registracija ističe danas", .red) }
        if n <= 30 { return ("Registracija ističe za \(n) \(n == 1 ? "dan" : "dana") (\(ContractText.date(d)))", .orange) }
        return ("Registracija važi do \(ContractText.date(d)) (još \(n) dana)", .green)
    }
}

/// On the saobraćajna screen: the registration date, typed once, and the reminder.
struct RegistrationRow: View {
    let doc: CardDocument
    @ObservedObject private var store = RegistrationReminders.shared
    @ObservedObject private var license = License.shared
    @State private var editing = false
    @State private var picked = Calendar.current.date(byAdding: .year, value: 1, to: Date())!
    @State private var message: String?

    private var id: String { RegistrationReminders.id(doc) }
    private var label: String { [doc.value("Registarska oznaka"), doc.surname].filter { !$0.isEmpty }.joined(separator: " ") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !license.allows(.reminder) {
                Label(t("Podsetnik za registraciju: paket Lični"), systemImage: "lock").foregroundStyle(.secondary)
            } else if let d = store.date(id), !editing {
                let (text, color) = RegistrationReminders.status(d)
                HStack(spacing: 10) {
                    Label(t(text), systemImage: "bell.fill").foregroundStyle(color).fontWeight(.semibold)
                    Button(t("Promeni")) { picked = d; editing = true }.buttonStyle(.plain).foregroundStyle(Color.brand)
                }
                Text(t("macOS vas podseća 30 i 7 dana pre isteka i na dan isteka, i kada je aplikacija zatvorena."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(t("Do kada važi registracija? Prepišite datum sa registracione nalepnice ili potvrde o registraciji, a aplikacija će vas podsetiti na vreme."))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    DatePicker(t("Registracija važi do"), selection: $picked, displayedComponents: .date)
                        .datePickerStyle(.field).fixedSize()
                    Button(t("Sačuvaj i podseti me")) { save(picked) }.buttonStyle(SoftButtonStyle(prominent: true))
                        .help(t("macOS vas obaveštava 30 i 7 dana pre isteka i na dan isteka."))
                    if store.date(id) != nil {
                        Button(t("Ukloni")) { save(nil) }.buttonStyle(SoftButtonStyle())
                        Button(t("Odustani")) { editing = false }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
            }
            if let message { Text(t(message)).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func save(_ d: Date?) {
        Task {
            message = await store.set(id, until: d, label: label)
            editing = false
        }
    }
}

// MARK: - Ownership change guide

/// What a buyer and seller do after signing a vehicle sales contract. Points where sources disagree
/// (who pays the transfer tax, the exact deadlines) send the reader to the official source instead of guessing.
struct OwnershipGuide: View {
    @Environment(\.dismiss) private var dismiss

    private let steps: [(String, String)] = [
        ("Pre kupovine", "Proverite u registru založnog prava (APR) da vozilo nije pod zalogom: pretraga po broju šasije je besplatna. Prazan rezultat nije potpuna garancija, pa APR savetuje i pretragu po prodavcu (ime i matični broj). Uporedite broj šasije sa saobraćajne sa brojem na vozilu."),
        ("Ugovor", "Napravite ugovor o kupoprodaji vozila u aplikaciji (Ugovori › Kupoprodaja vozila): podaci prodavca, kupca i vozila se upisuju sa kartica. Odštampajte ga u tri primerka."),
        ("Overa potpisa", "Prodavac i kupac zajedno overavaju potpise na ugovoru kod javnog beležnika. Ponesite lične karte i saobraćajnu. Bez overe MUP ne menja vlasnika."),
        ("Porez", "Za polovno vozilo plaća se porez na prenos apsolutnih prava, 2,5% od vrednosti vozila. Prijava (obrazac PPI-4) podnosi se Poreskoj upravi u roku od 30 dana od overe ugovora, a porez se plaća po rešenju. Ko plaća porez piše u ugovoru (u šablonu aplikacije: kupac). Detalje proverite na sajtu Poreske uprave ili na eUpravi."),
        ("Osiguranje i tehnički", "Kupac zaključuje polisu obaveznog osiguranja na svoje ime. Ako registracija ističe uskoro, tehnički pregled i registraciju možete uraditi odmah uz promenu vlasnika."),
        ("MUP", "Kupac podnosi zahtev za promenu vlasnika u policijskoj upravi: overen ugovor, saobraćajna dozvola, lična karta, dokaz o plaćenom porezu i polisa. Uradite to što pre posle overe; vozilo registrovano na drugom području se prenosi u policijskoj upravi kupca."),
        ("Posle", "Kupac dobija novu saobraćajnu. Prodavac neka sačuva svoj primerak ugovora: njime dokazuje od kog dana vozilo nije njegovo (kazne, nezgode)."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(t("Promena vlasnika vozila: korak po korak")).font(.title2.weight(.semibold))
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Circle().fill(Color.brand))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t(s.0)).font(.headline)
                        Text(t(s.1)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text(t("Propisi i takse se menjaju. Pre odlaska proverite na eUpravi i sajtu Poreske uprave."))
                .font(.callout).foregroundStyle(.tertiary)
            HStack {
                Button(t("Otvori eUpravu")) { NSWorkspace.shared.open(URL(string: "https://euprava.gov.rs")!) }.buttonStyle(SoftButtonStyle())
                Button(t("Poreska uprava")) { NSWorkspace.shared.open(URL(string: "https://www.purs.gov.rs")!) }.buttonStyle(SoftButtonStyle())
                Button(t("Registar zaloga (APR)")) { PledgeCheck.open(vin: "") }.buttonStyle(SoftButtonStyle())
                Spacer()
                Button(t("Zatvori")) { dismiss() }.buttonStyle(SoftButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 620)
    }
}

// MARK: - Pledge check, work order, calls

/// APR's pledge register has no link that searches by VIN directly: the VIN goes to the clipboard and the search page opens.
enum PledgeCheck {
    static let url = URL(string: "https://www.apr.gov.rs/registri/zalozno-pravo/pretrazivanje-podataka.2180.html")!
    static let help = "Kopira broj šasije i otvara pretragu registra založnog prava (APR). U polje „Broj šasije“ nalepite broj sa ⌘V. Prazan rezultat nije potpuna garancija: APR savetuje i pretragu po vlasniku."

    static func open(vin: String) {
        if !vin.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(vin, forType: .string)
        }
        NSWorkspace.shared.open(url)
    }
}

@MainActor
enum WorkOrder {
    /// Opens "Radni nalog" with the vehicle filled in, on the "Obrasci za firme" screen.
    static func open(_ doc: CardDocument, km: String = "", complaint: String = "", monitor: CardMonitor) {
        let d = ContractDraft.shared
        d.start(ContractTemplate.workOrder)
        d.take(doc)
        if !km.trimmingCharacters(in: .whitespaces).isEmpty { d.values["km"] = km }
        if !complaint.trimmingCharacters(in: .whitespaces).isEmpty { d.values["complaint"] = complaint }
        monitor.route = .forms
    }
}

/// Calls and messages go through the phone paired with this Mac (tel: and sms: links).
enum Contact {
    static func digits(_ phone: String) -> String { phone.filter { $0.isNumber || $0 == "+" } }

    static func call(_ phone: String) {
        if let u = URL(string: "tel:\(digits(phone))") { NSWorkspace.shared.open(u) }
    }

    /// Opens a new message with the text; the text is also copied, in case the message window opens empty.
    static func message(_ phone: String, _ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let body = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let u = URL(string: "sms:\(digits(phone))&body=\(body)") { NSWorkspace.shared.open(u) }
    }
}

// MARK: - Evidencija vozila

/// A vehicle in the registry of a car service, tyre shop, car wash or inspection station.
/// The owner's JMBG is not kept: only what is needed to recognize the vehicle and call its owner.
struct Vehicle: Codable, Identifiable, Hashable {
    struct Visit: Codable, Hashable, Identifiable {
        var id = UUID()
        var date: Date
        var km = ""
        var work = ""
    }

    /// VIN, or the plate when the card has no VIN.
    let id: String
    var plate, make, model, year, color, fuel, owner, ownerAddress: String
    var phone = "", note = ""
    var created: Date
    var visits: [Visit]
    var nextService: Date?
    /// When the owner was last called or messaged about a service or registration; hides the vehicle from "Treba pozvati" for a week.
    var contacted: Date?

    var makeModel: String { [make, model].filter { !$0.isEmpty }.joined(separator: " ") }
    var lastVisit: Date { visits.map(\.date).max() ?? created }
    var visitCount: Int { visits.count }
    var lastKm: String { visits.sorted { $0.date < $1.date }.last { !$0.km.isEmpty }?.km ?? "" }
    var serviceSort: Double { nextService?.timeIntervalSince1970 ?? .greatestFiniteMagnitude }

    /// The vehicle as a card, for forms opened from the registry without the saobraćajna in the reader.
    var document: CardDocument {
        let name = owner.split(separator: " ", maxSplits: 1).map(String.init)
        let fields = [("Registarska oznaka", plate), ("Marka", make), ("Model", model), ("Godina proizvodnje", year), ("Boja", color),
                      ("Pogonsko gorivo", fuel), ("Broj šasije", id == plate ? "" : id), ("Ime", name.first ?? ""),
                      ("Prezime ili naziv", name.count > 1 ? name[1] : ""), ("Adresa", ownerAddress)]
        return CardDocument(kind: .vehicle, givenName: plate, surname: makeModel, personalNumber: id, photo: nil, expiry: "",
                            groups: [FieldGroup(title: "Vozilo", fields: fields.filter { !$0.1.isEmpty }.map { Field(label: $0.0, value: $0.1) })])
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let latin = { (s: String) in s.applyingTransform(.toLatin, reverse: false) ?? s }
        let hay = [plate, makeModel, year, color, owner, ownerAddress, phone, note, id].joined(separator: " ")
        // "BG 123-AB" finds "BG123AB": spaces and dashes are ignored in plates
        let compact = { (s: String) in s.filter { $0.isLetter || $0.isNumber } }
        return q.split(separator: " ").allSatisfy { w in
            latin(hay).range(of: latin(String(w)), options: opts) != nil
        } || compact(latin(plate)).range(of: compact(latin(q)), options: opts) != nil
    }
}

@MainActor
final class VehicleStore: ObservableObject {
    /// --demo: invented vehicles in a temporary folder (screenshots), never the real registry.
    static let shared: VehicleStore = CommandLine.arguments.contains("--demo") ? demo() : VehicleStore(dir: HistoryStore.dir)

    private static func demo() -> VehicleStore {
        let s = VehicleStore(dir: FileManager.default.temporaryDirectory.appendingPathComponent("citac-demo-\(UUID().uuidString)"))
        let cars = [("NS042KM", "VOLKSWAGEN", "GOLF", "2016", "Marko Ilić"), ("BG771TR", "FIAT", "PUNTO", "2011", "Ana Jović"),
                    ("NI305AA", "TOYOTA", "YARIS", "2020", "Nikola Stanić"), ("BG118ZZ", "RENAULT", "CLIO", "2014", "Ivana Lukić"),
                    ("KG220PP", "OPEL", "ASTRA", "2009", "Vuk Nikolić"), ("BG990SK", "ŠKODA", "FABIA", "2018", "Sara Babić")]
        let now = Date(), day = 86400.0
        for (i, c) in cars.enumerated() {
            let doc = CardDocument(kind: .vehicle, givenName: c.0, surname: c.1 + " " + c.2, personalNumber: "VIN0000000000000\(i)", photo: nil, expiry: "",
                                   groups: [FieldGroup(title: "Vozilo", fields: [
                                       Field(label: "Registarska oznaka", value: c.0), Field(label: "Marka", value: c.1), Field(label: "Model", value: c.2),
                                       Field(label: "Godina proizvodnje", value: c.3), Field(label: "Broj šasije", value: "VIN0000000000000\(i)"),
                                       Field(label: "Ime", value: c.4.components(separatedBy: " ")[0]),
                                       Field(label: "Prezime ili naziv", value: c.4.components(separatedBy: " ")[1])])])
            let v = s.register(doc, at: now.addingTimeInterval(-Double(200 - i * 30) * day), km: "\(120 + i * 15).000", work: "Mali servis")
            for back in stride(from: 150 - i * 20, to: 0, by: -(40 + i * 9)) {
                s.addVisit(v.id, at: now.addingTimeInterval(-Double(back) * day), km: "\(130 + i * 15 + back / 10).000",
                           work: ["Zamena guma", "Pranje", "Veliki servis", "Kočnice"][(back + i) % 4])
            }
            s.update(v.id) { $0.nextService = now.addingTimeInterval(Double([5, 40, -3, 90, 12, 200][i]) * day); $0.phone = "06\(i)123456\(i)" }
        }
        return s
    }

    @Published private(set) var vehicles: [Vehicle] = []
    private let dir: URL
    private var file: URL { dir.appendingPathComponent("vozila.json") }

    init(dir: URL) {
        self.dir = dir
        if let data = try? Data(contentsOf: file), let list = try? Self.decoder.decode([Vehicle].self, from: data) { vehicles = list }
    }

    func find(_ doc: CardDocument) -> Vehicle? { vehicles.first { $0.id == RegistrationReminders.id(doc) } }

    /// New vehicle with its first visit; a known one gets a visit and its data refreshed from the card
    /// (a new owner or new plates after a sale).
    @discardableResult
    func register(_ doc: CardDocument, at now: Date = Date(), km: String = "", work: String = "") -> Vehicle {
        let id = RegistrationReminders.id(doc)
        let visit = Vehicle.Visit(date: now, km: km.trimmingCharacters(in: .whitespaces), work: work.trimmingCharacters(in: .whitespacesAndNewlines))
        var v = vehicles.first { $0.id == id }
            ?? Vehicle(id: id, plate: "", make: "", model: "", year: "", color: "", fuel: "", owner: "", ownerAddress: "", created: now, visits: [])
        v.plate = doc.value("Registarska oznaka"); v.make = doc.value("Marka"); v.model = doc.value("Model")
        v.year = doc.value("Godina proizvodnje"); v.color = doc.value("Boja"); v.fuel = doc.value("Pogonsko gorivo")
        v.owner = doc.field("Vlasnik"); v.ownerAddress = doc.value("Adresa")
        v.visits.append(visit)
        let known = vehicles.contains { $0.id == id }
        if let i = vehicles.firstIndex(where: { $0.id == id }) { vehicles[i] = v } else { vehicles.append(v) }
        save()
        ProcessingLog.add(known ? "Dolazak vozila" : "Upisano vozilo", doc, who: v.plate)
        return v
    }

    func addVisit(_ id: String, at now: Date = Date(), km: String = "", work: String = "") {
        update(id) { $0.visits.append(Vehicle.Visit(date: now, km: km, work: work)) }
    }

    func update(_ id: String, _ change: (inout Vehicle) -> Void) {
        guard let i = vehicles.firstIndex(where: { $0.id == id }) else { return }
        change(&vehicles[i])
        save()
    }

    func removeVisit(_ id: String, _ visit: Vehicle.Visit.ID) { update(id) { $0.visits.removeAll { $0.id == visit } } }

    func delete(_ v: Vehicle) {
        ProcessingLog.add("Obrisano vozilo", who: v.plate)
        vehicles.removeAll { $0.id == v.id }
        save()
    }

    nonisolated static func csv(_ list: [Vehicle], registration: [String: Date]) -> Data {
        CSV.table([["Registarska oznaka", "Marka i model", "Godina", "Boja", "Gorivo", "Broj šasije", "Vlasnik", "Adresa vlasnika", "Telefon",
                    "Napomena", "Upisano", "Dolazaka", "Poslednji dolazak", "Poslednja kilometraža", "Sledeći servis", "Registracija do"]] + list.map { v in
            [v.plate, v.makeModel, v.year, v.color, v.fuel, v.id, v.owner, v.ownerAddress, v.phone, v.note, CSV.time(v.created),
             "\(v.visitCount)", CSV.time(v.lastVisit), v.lastKm, v.nextService.map(ContractText.date) ?? "", registration[v.id].map(ContractText.date) ?? ""]
        })
    }

    nonisolated static func visitsCSV(_ list: [Vehicle]) -> Data {
        let rows = list.flatMap { v in v.visits.map { (v, $0) } }.sorted { $0.1.date > $1.1.date }
        return CSV.table([["Registarska oznaka", "Vozilo", "Datum", "Kilometraža", "Urađeno"]]
                         + rows.map { [$0.0.plate, $0.0.makeModel, CSV.time($0.1.date), $0.1.km, $0.1.work] })
    }

    private func save() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? Self.encoder.encode(vehicles) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

/// Top of "Evidencija vozila": the saobraćajna in the reader, a new vehicle or a known one, one button.
struct ReaderVehicle: View {
    @ObservedObject private var store = VehicleStore.shared
    @EnvironmentObject var monitor: CardMonitor
    @Binding var selection: Vehicle.ID?
    @ObservedObject private var registration = RegistrationReminders.shared
    @State private var km = ""
    @State private var work = ""
    @State private var result: String?
    @State private var extend = true

    static let jobs = ["Mali servis", "Veliki servis", "Gume", "Kočnice", "Pranje", "Tehnički pregled"]
    private var picked: [String] { work.components(separatedBy: ", ").filter { !$0.isEmpty } }
    private var inspection: Bool { picked.contains("Tehnički pregled") }

    /// After a technical inspection the registration runs a year from the old expiry (renewed up to 30 days early), or from today.
    nonisolated static func renewed(_ old: Date?, today: Date = Date()) -> Date {
        let cal = Calendar.current
        guard let old, RegistrationReminders.daysLeft(old, from: today) >= 0 else { return cal.date(byAdding: .year, value: 1, to: today)! }
        return cal.date(byAdding: .year, value: 1, to: old)!
    }

    var body: some View {
        Panel {
            Group {
                if let doc = monitor.current, doc.kind == .vehicle { card(doc) } else { empty }
            }
            .padding(14)
        }
        .onAppear {
            // Screenshots: --select-vehicle opens the first vehicle, --demo-workorder the work order for the card in the reader
            let args = CommandLine.arguments
            guard args.contains("--demo") else { return }
            if args.contains("--select-vehicle") { selection = store.vehicles.first?.id }
            if args.contains("--demo-workorder"), let d = monitor.current, d.kind == .vehicle {
                WorkOrder.open(d, km: "84.250", complaint: "Mali servis, škripe kočnice napred", monitor: monitor)
            }
        }
        .onChangeOf(monitor.current?.id) { _, _ in
            result = nil; km = ""; work = ""
            if let doc = monitor.current, doc.kind == .vehicle, let v = store.find(doc) { selection = v.id }
        }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Image(systemName: "car").font(.title2).foregroundStyle(.secondary).frame(width: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(t("Ubacite saobraćajnu dozvolu")).font(.headline)
                Text(t("Novo vozilo upisujete jednim klikom. Za poznato vozilo odmah vidite istoriju i beležite novi dolazak."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func card(_ doc: CardDocument) -> some View {
        let known = store.find(doc)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: "car.fill").font(.title).foregroundStyle(.secondary).frame(width: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t(doc.value("Registarska oznaka") + " · " + doc.surname)).font(.headline)
                    Text(t(result ?? (known.map { "U evidenciji od \(ContractText.date($0.created)) · dolazaka: \($0.visitCount) · poslednji \(ReaderMember.when($0.lastVisit))" + ($0.lastKm.isEmpty ? "" : " · \($0.lastKm) km") }
                                      ?? "Novo vozilo: još nije u evidenciji.")))
                        .font(.callout).foregroundStyle(known == nil && result == nil ? Color.brand : .secondary)
                    if let n = known?.nextService {
                        let late = RegistrationReminders.daysLeft(n) < 0
                        Text(t("Sledeći servis: \(ContractText.date(n))" + (late ? " (prošao)" : ""))).font(.callout.weight(.semibold))
                            .foregroundStyle(late ? .red : .secondary)
                    }
                }
                Spacer()
            }
            HStack(spacing: 6) {
                ForEach(Self.jobs, id: \.self) { j in
                    Button(t(j)) { toggle(j) }.buttonStyle(SoftButtonStyle(prominent: picked.contains(j))).font(.callout)
                }
            }
            .help(t("Brz izbor posla. Klik dodaje ili uklanja posao iz opisa; opis možete i dopisati."))
            HStack(spacing: 10) {
                TextField(t("Kilometraža"), text: $km).textFieldStyle(.roundedBorder).frame(width: 120)
                TextField(t("Šta je urađeno (izaberite gore ili upišite)"), text: $work).textFieldStyle(.roundedBorder)
            }
            if inspection && License.shared.allows(.reminder) {
                let until = Self.renewed(registration.date(RegistrationReminders.id(doc)))
                Toggle(t("Registracija produžena do \(ContractText.date(until)) (podsetnik se pomera)"), isOn: $extend)
                    .toggleStyle(.checkbox).font(.callout)
                    .help(t("Posle tehničkog pregleda i registracije: nov datum isteka, godinu dana od starog. Podsetnik vlasniku stiže na vreme sledeće godine."))
            }
            HStack(spacing: 10) {
                Button { enter(doc, known: known != nil) } label: {
                    Label(t(known == nil ? "Upiši vozilo" : "Zabeleži dolazak"), systemImage: known == nil ? "plus.circle" : "checkmark.circle")
                }
                .buttonStyle(SoftButtonStyle(prominent: true)).fixedSize()
                .help(t(known == nil ? "Upisuje vozilo i vlasnika, sa prvim dolaskom." : "Beleži dolazak sa kilometražom i opisom posla."))
                Button { WorkOrder.open(doc, km: km, complaint: work, monitor: monitor) } label: {
                    Label(t("Radni nalog"), systemImage: "wrench.and.screwdriver")
                }
                .buttonStyle(SoftButtonStyle()).fixedSize()
                .disabled(!License.shared.allows(.forms))
                .help(t("Otvara radni nalog sa ovim vozilom, kilometražom i opisom posla, spreman za štampu."))
                Button { PledgeCheck.open(vin: doc.value("Broj šasije")) } label: {
                    Label(t("Proveri zalogu"), systemImage: "checkmark.shield")
                }
                .buttonStyle(SoftButtonStyle()).fixedSize()
                .help(t(PledgeCheck.help))
            }
        }
    }

    private func toggle(_ job: String) {
        var p = picked
        if let i = p.firstIndex(of: job) { p.remove(at: i) } else { p.append(job) }
        work = p.joined(separator: ", ")
    }

    private func enter(_ doc: CardDocument, known: Bool) {
        let v = store.register(doc, km: km, work: work)
        selection = v.id
        var msg = known ? "Zabeležen dolazak br. \(v.visitCount)." : "Upisano vozilo \(v.plate)."
        if inspection && extend && License.shared.allows(.reminder) {
            let id = RegistrationReminders.id(doc), until = Self.renewed(registration.date(id))
            let label = [doc.value("Registarska oznaka"), doc.surname].filter { !$0.isEmpty }.joined(separator: " ")
            Task { _ = await registration.set(id, until: until, label: label) }
            msg += " Registracija važi do \(ContractText.date(until))."
        }
        result = msg
        km = ""; work = ""
    }
}

struct VehiclesView: View {
    @ObservedObject private var store = VehicleStore.shared
    @ObservedObject private var registration = RegistrationReminders.shared
    @State private var query = ""
    @State private var show = "Sva"
    @State private var selection: Vehicle.ID?
    @State private var sort = [KeyPathComparator(\Vehicle.lastVisit, order: .reverse)]
    @State private var confirmDelete: Vehicle?

    private static let filters = ["Sva", "Servis u narednih 14 dana", "Servis prošao", "Registracija ističe za 30 dana", "Bez dolaska 6+ meseci"]

    private func regDays(_ v: Vehicle) -> Int? { registration.date(v.id).map { RegistrationReminders.daysLeft($0) } }
    private func serviceDays(_ v: Vehicle) -> Int? { v.nextService.map { RegistrationReminders.daysLeft($0) } }

    private var shown: [Vehicle] {
        store.vehicles.filter { v in
            guard v.matches(query) else { return false }
            switch show {
            case "Servis u narednih 14 dana": return (0...14).contains(serviceDays(v) ?? -1)
            case "Servis prošao": return (serviceDays(v) ?? 0) < 0
            case "Registracija ističe za 30 dana": return (regDays(v) ?? 99) <= 30
            case "Bez dolaska 6+ meseci": return Date().timeIntervalSince(v.lastVisit) > 182 * 86400
            default: return true
            }
        }.sorted(using: sort)
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(t("Evidencija vozila")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                        Spacer()
                        if !store.vehicles.isEmpty {
                            Menu(t("Izvezi")) {
                                Button(t("Vozila (Excel, CSV)…")) { _ = Output.save(VehicleStore.csv(shown, registration: registration.dates), name: "vozila", type: "csv") }
                                Button(t("Svi dolasci (Excel, CSV)…")) { _ = Output.save(VehicleStore.visitsCSV(shown), name: "dolasci-vozila", type: "csv") }
                            }
                            .fixedSize()
                            .help(t("Izvozi vozila koja su sada u tabeli (posle pretrage i filtera) u tabelu za Excel."))
                        }
                    }
                    Text(t("Za auto servise, vulkanizere, perionice i tehničke preglede. Ubacite saobraćajnu: novo vozilo upisujete jednim klikom, a za poznato beležite dolazak, kilometražu i šta je urađeno. Podaci se čuvaju samo na ovom Mac-u, a JMBG vlasnika se ne čuva."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ReaderVehicle(selection: $selection)
                if !toCall.isEmpty { callList }
                if !store.vehicles.isEmpty {
                    stats
                    filters
                    table
                    if let id = selection, let v = store.vehicles.first(where: { $0.id == id }) { VehicleDetail(vehicle: v, onDelete: { confirmDelete = v }).id(v.id) }
                }
                Color.clear.frame(height: 0).id("bottom")
            }
            .padding(28).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear {   // screenshots of the vehicle detail
            if CommandLine.arguments.contains("--select-vehicle") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proxy.scrollTo("bottom") } }
        }
        }
        .confirmationDialog(t("Obrisati vozilo iz evidencije?"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(t("Obriši"), role: .destructive) { if let v = confirmDelete { store.delete(v); selection = nil } }
        } message: {
            Text(t("Brišu se podaci vozila i svi njegovi dolasci. Ovo ne može da se vrati."))
        }
    }

    /// Owners to call: service within 14 days (or missed in the last 60), registration within 30 days (or expired in the last 30).
    /// A vehicle marked "Pozvan" stays off the list for 7 days.
    private var toCall: [(vehicle: Vehicle, reason: String, days: Int, registration: Bool)] {
        store.vehicles.compactMap { v in
            if let c = v.contacted, Date().timeIntervalSince(c) < 7 * 86400 { return nil }
            if let n = serviceDays(v), (-60...14).contains(n), let d = v.nextService {
                return (v, n < 0 ? "servis je bio zakazan za \(ContractText.date(d))" : n == 0 ? "servis danas" : "servis za \(n) \(n == 1 ? "dan" : "dana") (\(ContractText.date(d)))", n, false)
            }
            if let n = regDays(v), (-30...30).contains(n), let d = registration.date(v.id) {
                return (v, n < 0 ? "registracija je istekla \(ContractText.date(d))" : n == 0 ? "registracija ističe danas" : "registracija ističe za \(n) \(n == 1 ? "dan" : "dana") (\(ContractText.date(d)))", n, true)
            }
            return nil
        }
        .sorted { $0.days < $1.days }
    }

    nonisolated static func reminderText(_ v: Vehicle, registrationUntil: Date?, firm: String) -> String {
        let car = v.plate + (v.makeModel.isEmpty ? "" : " (\(v.makeModel))")
        let body = registrationUntil.map { "Poštovani, registracija vozila \(car) ističe \(ContractText.date($0)). Tehnički pregled i registraciju možete uraditi do 30 dana pre isteka. Pozovite nas da zakažemo termin." }
            ?? "Poštovani, podsećamo vas da je vreme za servis vozila \(car). Pozovite nas da zakažemo termin."
        return firm.isEmpty ? body : body + "\n" + firm
    }

    private var callList: some View {
        let firm = UserDefaults.standard.string(forKey: "form.workorder.firm") ?? ""   // the firm typed on the work order
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(t("Treba pozvati (\(toCall.count))"), systemImage: "phone.arrow.up.right").font(.headline)
                Spacer()
                Text(t("Poziv i poruka idu preko telefona povezanog sa ovim Mac-om.")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(toCall, id: \.vehicle.id) { item in
                let v = item.vehicle
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim(v.plate + " · " + v.makeModel) + t(v.owner.isEmpty ? "" : " · " + v.owner)).fontWeight(.medium).lineLimit(1)
                        Text(t(item.reason)).font(.callout).foregroundStyle(item.days < 0 ? .red : item.days <= 7 ? .orange : .secondary)
                    }
                    Spacer()
                    if v.phone.isEmpty {
                        Button(t("Upiši telefon")) { selection = v.id }.buttonStyle(.plain).foregroundStyle(Color.brand).font(.callout)
                            .help(t("Otvara podatke vozila ispod tabele, gde upisujete broj vlasnika."))
                    } else {
                        Text(v.phone).font(.callout.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
                        Button { Contact.call(v.phone) } label: { Label(t("Pozovi"), systemImage: "phone") }
                            .buttonStyle(SoftButtonStyle()).font(.callout)
                        Button { Contact.message(v.phone, Self.reminderText(v, registrationUntil: item.registration ? registration.date(v.id) : nil, firm: firm)) } label: {
                            Label(t("Poruka"), systemImage: "message")
                        }
                        .buttonStyle(SoftButtonStyle()).font(.callout)
                        .help(t("Otvara poruku sa podsetnikom za vlasnika. Tekst je i kopiran, ako ga treba nalepiti."))
                    }
                    Button { store.update(v.id) { $0.contacted = Date() } } label: { Label(t("Pozvan"), systemImage: "checkmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
                        .help(t("Sklanja vozilo sa ovog spiska na 7 dana."))
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orange.opacity(0.25), lineWidth: 0.5))
    }

    private var stats: some View {
        let cal = Calendar.current, now = Date(), all = store.vehicles
        let visits = all.flatMap(\.visits).map(\.date)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            tile("\(all.count)", "vozila ukupno")
            tile("\(visits.filter { cal.isDateInToday($0) }.count)", "dolazaka danas")
            tile("\(visits.filter { cal.isDate($0, equalTo: now, toGranularity: .month) }.count)", "dolazaka ovog meseca")
            tile("\(toCall.count)", "treba pozvati")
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

    private var filters: some View {
        HStack(spacing: 12) {
            TextField(t("Pretraga: tablice, vozilo, vlasnik, telefon"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            Picker(t("Prikaži"), selection: $show) { ForEach(Self.filters, id: \.self) { Text(t($0)).tag($0) } }.fixedSize()
            Spacer()
            Text(t("\(shown.count) od \(store.vehicles.count)")).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var table: some View {
        Table(shown, selection: $selection, sortOrder: $sort) {
            TableColumn(t("Tablice"), value: \.plate) { v in Text(v.plate).fontWeight(.medium) }.width(min: 64, ideal: 70)
            TableColumn(t("Vozilo"), value: \.make) { v in Text(v.makeModel).help(verbatim(v.makeModel) + t((v.year.isEmpty ? "" : ", \(v.year).") + " Dolazaka: \(v.visitCount)")) }.width(min: 90, ideal: 125)
            TableColumn(t("Vlasnik"), value: \.owner) { v in Text(t(v.owner)) }.width(min: 80, ideal: 86)
            TableColumn(t("Telefon"), value: \.phone) { v in Text(v.phone).monospacedDigit() }.width(min: 80, ideal: 84)
            TableColumn(t("Poslednji put"), value: \.lastVisit) { v in Text(ContractText.date(v.lastVisit)) }.width(90)
            TableColumn(t("Servis"), value: \.serviceSort) { v in
                Text(v.nextService.map(ContractText.date) ?? "").foregroundStyle((serviceDays(v) ?? 1) < 0 ? .red : (serviceDays(v) ?? 99) <= 14 ? .orange : .primary)
            }
            .width(76)
            TableColumn(t("Registracija")) { v in
                Text(registration.date(v.id).map(ContractText.date) ?? "").foregroundStyle((regDays(v) ?? 99) <= 30 ? .orange : .primary)
            }
            .width(80)
        }
        .frame(height: 300)
        .contextMenu(forSelectionType: Vehicle.ID.self) { ids in
            if let id = ids.first, let v = store.vehicles.first(where: { $0.id == id }) {
                Button(t("Obriši vozilo…"), role: .destructive) { confirmDelete = v }
            }
        }
    }
}

/// The selected vehicle: data from the card, what the shop adds (phone, note, next service, registration), every visit.
struct VehicleDetail: View {
    let vehicle: Vehicle
    let onDelete: () -> Void
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var store = VehicleStore.shared
    @ObservedObject private var registration = RegistrationReminders.shared
    @State private var phone = ""
    @State private var note = ""

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(vehicle.plate + " · " + vehicle.makeModel).font(.title3.weight(.semibold))
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Godina", vehicle.year); row("Boja", vehicle.color); row("Gorivo", vehicle.fuel); row("Broj šasije", vehicle.id)
                    row("Vlasnik", vehicle.owner); row("Adresa", vehicle.ownerAddress); row("Upisano", ReaderMember.when(vehicle.created))
                }
                .font(.callout)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text(t("Telefon")).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField(t("broj vlasnika"), text: $phone, onCommit: savePhone).textFieldStyle(.roundedBorder).frame(width: 160)
                            if !Contact.digits(phone).isEmpty {
                                Button { savePhone(); Contact.call(phone) } label: { Image(systemName: "phone") }.buttonStyle(.plain).foregroundStyle(Color.brand)
                                    .help(t("Poziva vlasnika preko telefona povezanog sa ovim Mac-om."))
                            }
                        }
                    }
                    GridRow {
                        Text(t("Napomena")).foregroundStyle(.secondary)
                        TextField(t("npr. gume na lageru, dimenzija 205/55 R16"), text: $note, onCommit: saveNote).textFieldStyle(.roundedBorder).frame(width: 300)
                    }
                    GridRow {
                        Text(t("Sledeći servis")).foregroundStyle(.secondary)
                        HStack {
                            if let n = vehicle.nextService {
                                DatePicker("", selection: Binding(get: { n }, set: { d in store.update(vehicle.id) { $0.nextService = d } }), displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.field).fixedSize()
                                Button(t("Ukloni")) { store.update(vehicle.id) { $0.nextService = nil } }.buttonStyle(.plain).foregroundStyle(.secondary)
                            } else {
                                Menu(t("Zakaži")) {
                                    ForEach([1, 3, 6, 12], id: \.self) { m in
                                        Button(t("Za \(m) \(m == 1 ? "mesec" : "meseci")")) {
                                            store.update(vehicle.id) { $0.nextService = Calendar.current.date(byAdding: .month, value: m, to: Date()) }
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                        }
                    }
                    GridRow {
                        Text(t("Registracija")).foregroundStyle(.secondary)
                        HStack {
                            if let d = registration.date(vehicle.id) {
                                DatePicker("", selection: Binding(get: { d }, set: setRegistration), displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.field).fixedSize()
                                let n = RegistrationReminders.daysLeft(d)
                                Text(t(n < 0 ? "istekla" : n == 0 ? "ističe danas" : n <= 30 ? "ističe za \(n) \(n == 1 ? "dan" : "dana")" : "još \(n) dana"))
                                    .foregroundStyle(RegistrationReminders.status(d).1)
                            } else if License.shared.allows(.reminder) {
                                Button(t("Unesi datum")) { setRegistration(Calendar.current.date(byAdding: .year, value: 1, to: Date())!) }
                                    .buttonStyle(.plain).foregroundStyle(Color.brand)
                                    .help(t("Datum sa registracione nalepnice. Podsetnik stiže 30 i 7 dana pre isteka i na dan isteka."))
                            } else {
                                Text(t("podsetnik: paket Lični")).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .font(.callout)
                HStack(spacing: 8) {
                    Button { WorkOrder.open(vehicle.document, monitor: monitor) } label: { Label(t("Radni nalog"), systemImage: "wrench.and.screwdriver") }
                        .buttonStyle(SoftButtonStyle()).disabled(!License.shared.allows(.forms))
                        .help(t("Otvara radni nalog sa podacima ovog vozila, bez ubacivanja saobraćajne."))
                    if vehicle.id != vehicle.plate {
                        Button { PledgeCheck.open(vin: vehicle.id) } label: { Label(t("Proveri zalogu"), systemImage: "checkmark.shield") }
                            .buttonStyle(SoftButtonStyle()).help(t(PledgeCheck.help))
                    }
                    Button(t("Obriši vozilo…"), role: .destructive, action: onDelete)
                        .buttonStyle(.plain).foregroundStyle(.red).padding(.leading, 6)
                }
                .font(.callout).padding(.top, 4)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 4) {
                Text(t("Dolasci (\(vehicle.visitCount))")).font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vehicle.visits.sorted { $0.date > $1.date }) { v in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ReaderMember.when(v.date) + (v.km.isEmpty ? "" : " · \(v.km) km")).font(.callout.monospacedDigit())
                                if !v.work.isEmpty { Text(t(v.work)).font(.callout).foregroundStyle(.secondary) }
                            }
                            .contextMenu { Button(t("Obriši dolazak"), role: .destructive) { store.removeVisit(vehicle.id, v.id) } }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 260, height: 200)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .onAppear { phone = vehicle.phone; note = vehicle.note }
        .onDisappear { savePhone(); saveNote() }
    }

    private func setRegistration(_ d: Date) {
        let label = [vehicle.plate, vehicle.makeModel].filter { !$0.isEmpty }.joined(separator: " ")
        Task { _ = await registration.set(vehicle.id, until: d, label: label) }
    }

    private func savePhone() { if phone != vehicle.phone { store.update(vehicle.id) { $0.phone = phone } } }
    private func saveNote() { if note != vehicle.note { store.update(vehicle.id) { $0.note = note } } }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(t(label)).foregroundStyle(.secondary)
            Text(t(value.isEmpty ? "–" : value)).textSelection(.enabled)
        }
    }
}
