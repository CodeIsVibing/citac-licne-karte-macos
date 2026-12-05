import SwiftUI
import Carbon.HIToolbox
import ApplicationServices

/// "Upiši u formu": ⌃⌥V types the data of the last read card into whatever form has the focus,
/// in any app or web page, field after field with Tab (or Enter) in between.
/// Needs the macOS Accessibility permission (posting key events).
@MainActor
final class AutoType: ObservableObject {
    static let shared = AutoType()

    /// Every field that can be typed, in the default order.
    nonisolated static let allFields = ["Ime", "Prezime", "Ime i prezime", "Ime jednog roditelja", "JMBG", "Datum rođenja", "Mesto rođenja",
                            "Pol", "Prebivalište", "Državljanstvo", "Broj dokumenta", "Dokument izdaje", "Datum izdavanja", "Važi do",
                            "LBO", "Broj zdravstvene kartice"]
    static let defaultOn: Set<String> = ["Ime", "Prezime", "JMBG", "Datum rođenja", "Prebivalište", "Broj dokumenta"]
    /// Fields typed from a vehicle registration card (saobraćajna), its own list and order.
    nonisolated static let vehicleFields = ["Registarska oznaka", "Marka", "Model", "Marka i model", "Broj šasije", "Broj motora",
                                "Godina proizvodnje", "Datum prve registracije", "Boja", "Kategorija", "Zapremina motora (cm³)",
                                "Snaga motora (kW)", "Pogonsko gorivo", "Masa (kg)", "Najveća dozvoljena masa (kg)",
                                "Broj mesta za sedenje", "Vlasnik", "Adresa vlasnika", "JMBG / matični broj vlasnika", "Korisnik",
                                "Broj saobraćajne"]
    static let vehicleDefaultOn: Set<String> = ["Registarska oznaka", "Marka", "Model", "Broj šasije", "Godina proizvodnje"]

    @Published var order: [String] { didSet { UserDefaults.standard.set(order, forKey: "autoTypeOrder") } }
    @Published var on: Set<String> { didSet { UserDefaults.standard.set(Array(on), forKey: "autoTypeOn") } }
    @Published var vehicleOrder: [String] { didSet { UserDefaults.standard.set(vehicleOrder, forKey: "autoTypeVehicleOrder") } }
    @Published var vehicleOn: Set<String> { didSet { UserDefaults.standard.set(Array(vehicleOn), forKey: "autoTypeVehicleOn") } }
    @Published var useEnter: Bool { didSet { UserDefaults.standard.set(useEnter, forKey: "autoTypeEnter") } }
    @Published var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "autoTypeEnabled"); register() } }
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published var lastEvent: String?
    /// When ⌃⌥V last typed: while the user works in another program, card insertion does not pull the app in front.
    private(set) var lastTyped: Date?

    private weak var monitor: CardMonitor?
    private var hotKey: EventHotKeyRef?
    private var handlerInstalled = false
    private var typing = false

    private init() {
        let d = UserDefaults.standard
        let saved = d.stringArray(forKey: "autoTypeOrder") ?? []
        // Saved order first, fields added in later versions at the end
        order = saved.filter(Self.allFields.contains) + Self.allFields.filter { !saved.contains($0) }
        on = Set(d.stringArray(forKey: "autoTypeOn") ?? Array(Self.defaultOn))
        let savedV = d.stringArray(forKey: "autoTypeVehicleOrder") ?? []
        vehicleOrder = savedV.filter(Self.vehicleFields.contains) + Self.vehicleFields.filter { !savedV.contains($0) }
        vehicleOn = Set(d.stringArray(forKey: "autoTypeVehicleOn") ?? Array(Self.vehicleDefaultOn))
        useEnter = d.bool(forKey: "autoTypeEnter")
        enabled = d.object(forKey: "autoTypeEnabled") as? Bool ?? true
    }

    var selected: [String] { order.filter(on.contains) }
    var vehicleSelected: [String] { vehicleOrder.filter(vehicleOn.contains) }
    func selected(for doc: CardDocument) -> [String] { doc.kind == .vehicle ? vehicleSelected : selected }

    /// What is typed for a document: values of the chosen fields, in order, in the app's script.
    /// Dates lose the trailing dot ("01.01.1990"), the form most date fields accept.
    nonisolated static func values(_ doc: CardDocument, fields: [String]) -> [String] {
        fields.map { f in
            var v = doc.field(f)
            if f.hasPrefix("Datum") || f == "Važi do", v.hasSuffix(".") { v.removeLast() }
            return v
        }
    }

    func start(monitor: CardMonitor) {
        self.monitor = monitor
        register()
    }

    func refreshTrust() { trusted = AXIsProcessTrusted() }

    /// The system dialog that sends the user to Privacy & Security > Accessibility.
    func askTrust() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Registers ⌃⌥V system-wide while enabled and the license allows it (no permission needed for the hotkey itself).
    func register() {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        guard enabled, License.shared.allows(.autoType), Bundle.main.bundleIdentifier != nil else { return }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                Task { @MainActor in await AutoType.shared.typeCurrent() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let id = EventHotKeyID(signature: OSType(0x43495443), id: 1)   // "CITC"
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }

    func typeCurrent() async {
        refreshTrust()
        guard !typing, License.shared.allows(.autoType) else { return }
        guard trusted else { lastEvent = "macOS još nije dozvolio kucanje. Otvorite „Upiši u formu“ i kliknite „Dozvoli“."; NSSound.beep(); return }
        guard let doc = monitor?.current else { lastEvent = "Nema očitane kartice."; NSSound.beep(); return }
        typing = true; defer { typing = false }
        // The user still holds ⌃⌥ from the shortcut: wait until they are released, or letters become shortcuts
        for _ in 0..<40 where !CGEventSource.flagsState(.combinedSessionState).intersection([.maskControl, .maskAlternate, .maskCommand]).isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        let vals = Self.values(doc, fields: selected(for: doc))
        for (i, v) in vals.enumerated() {
            for ch in t(v) { post(unicode: String(ch)); try? await Task.sleep(for: .milliseconds(6)) }
            if i < vals.count - 1 { post(key: CGKeyCode(useEnter ? kVK_Return : kVK_Tab)); try? await Task.sleep(for: .milliseconds(60)) }
        }
        lastTyped = Date()
        lastEvent = "Upisano: \(t(doc.fullName)), \(vals.count) \(vals.count == 1 ? "polje" : "polja")."
    }

    private func post(unicode s: String) {
        let utf16 = Array(s.utf16)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
            e.flags = []
            e.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            e.post(tap: .cghidEventTap)
        }
    }

    private func post(key: CGKeyCode) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { continue }
            e.flags = []
            e.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Screen

struct AutoTypeView: View {
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var auto = AutoType.shared
    @State private var sample = ""
    @State private var editing = false
    /// Which list "Promeni polja" edits: the ID card one or the vehicle one. Follows the card in the reader.
    @State private var vehicle = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Upiši u formu")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Otvorite formular u bilo kom programu ili na sajtu (hotelski program, rent-a-car, eTurista, auto servis, osiguranje), kliknite u prvo polje i pritisnite ⌃⌥V. Aplikacija ukuca podatke sa poslednje očitane kartice, polje po polje. Lična karta i saobraćajna imaju svaka svoj spisak polja."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !auto.trusted {
                    Panel {
                        HStack(spacing: 12) {
                            Image(systemName: "hand.raised").font(.title2).foregroundStyle(.orange).frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t("macOS treba da dozvoli kucanje")).font(.headline)
                                Text(t("U Podešavanjima sistema, pod Privatnost i bezbednost > Pristupačnost, uključite „Čitač lične karte“. Dozvola se daje jednom."))
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Button(t("Dozvoli")) { auto.askTrust() }.buttonStyle(SoftButtonStyle(prominent: true))
                                .help(t("Otvara Podešavanja sistema na mestu gde se uključuje dozvola."))
                        }
                        .padding(14)
                    }
                }
                Toggle(t("Prečica ⌃⌥V radi u svim programima"), isOn: $auto.enabled)
                    .help(t("Dok je aplikacija otvorena, ⌃⌥V kuca podatke sa kartice u polje u kom je kursor."))
                fieldList
                Picker(t("Između polja"), selection: $auto.useEnter) {
                    Text(t("Tab")).tag(false)
                    Text(t("Enter")).tag(true)
                }
                .pickerStyle(.segmented).fixedSize()
                .help(t("Većina formulara prelazi na sledeće polje tasterom Tab."))
                preview
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Probno polje")).font(.headline)
                    Text(t("Da vidite kako prečica radi bez otvaranja drugog programa: kliknite u polje ispod i pritisnite ⌃⌥V. Ovde Tab pravi razmak između podataka, a u pravom formularu prelazi u sledeće polje."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    TextEditor(text: $sample).font(.body).frame(height: 70)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                        .help(t("Kliknite ovde i pritisnite ⌃⌥V."))
                }
                if let e = auto.lastEvent { Text(t(e)).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear { auto.refreshTrust(); vehicle = monitor.current?.kind == .vehicle }
        .onChangeOf(monitor.current?.kind) { _, k in if let k { vehicle = k == .vehicle } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in auto.refreshTrust() }
    }

    /// The chosen fields in one line; "Promeni polja" opens the full list with checkboxes and arrows
    /// (the order is the order of the form).
    private var fieldList: some View {
        let chosen = vehicle ? auto.vehicleSelected : auto.selected
        return VStack(alignment: .leading, spacing: 8) {
            Picker(t("Kartica"), selection: $vehicle) {
                Text(t("Lična karta i knjižica")).tag(false)
                Text(t("Saobraćajna dozvola")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help(t("Svaka vrsta kartice ima svoj spisak polja. Prečica koristi spisak kartice koja je poslednja očitana."))
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(t("Polja koja se upisuju (\(chosen.count))")).font(.headline)
                    Text(t(chosen.isEmpty ? "Nijedno polje nije izabrano." : chosen.joined(separator: ", ")))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(t(editing ? "Gotovo" : "Promeni polja")) { editing.toggle() }
                    .buttonStyle(SoftButtonStyle(prominent: false)).fixedSize()
                    .help(t("Uključite ili isključite polja i poređajte ih redom kojim ih formular traži."))
            }
            if editing { fieldRows }
        }
    }

    private var fieldRows: some View {
        let order = vehicle ? $auto.vehicleOrder : $auto.order
        let on = vehicle ? $auto.vehicleOn : $auto.on
        return VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                ForEach(Array(order.wrappedValue.enumerated()), id: \.element) { i, f in
                    HStack {
                        Toggle(t(f), isOn: Binding(get: { on.wrappedValue.contains(f) }, set: { if $0 { on.wrappedValue.insert(f) } else { on.wrappedValue.remove(f) } }))
                            .toggleStyle(.checkbox)
                        Spacer()
                        Button { order.wrappedValue.swapAt(i, i - 1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).disabled(i == 0).help(t("Pomeri gore"))
                        Button { order.wrappedValue.swapAt(i, i + 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).disabled(i == order.wrappedValue.count - 1).help(t("Pomeri dole"))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(i % 2 == 0 ? Color.primary.opacity(0.03) : .clear)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
        }
    }

    @ViewBuilder private var preview: some View {
        if let d = monitor.current, (d.kind == .vehicle) == vehicle {
            let fields = auto.selected(for: d)
            let vals = AutoType.values(d, fields: fields)
            VStack(alignment: .leading, spacing: 4) {
                Text(t("Biće upisano")).font(.headline)
                Text(zip(fields, vals).map { t($0) + ": " + (t($1).isEmpty ? "(prazno)" : t($1)) }.joined(separator: "\n"))
                    .font(.callout.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        } else {
            Text(t(vehicle ? "Ubacite saobraćajnu dozvolu da vidite šta će biti upisano." : "Ubacite ličnu kartu da vidite šta će biti upisano."))
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
