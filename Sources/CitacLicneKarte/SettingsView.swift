import SwiftUI

/// Light or dark look; "system" follows macOS (the default).
enum Appearance {
    static let key = "appearance"
    @MainActor static func apply(_ value: String? = nil) {
        switch value ?? UserDefaults.standard.string(forKey: key) ?? "system" {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
}

/// Podešavanja (Cmd + ,): every on/off setting in one place, grouped by what it affects.
struct SettingsView: View {
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var license = License.shared
    @AppStorage(Script.key) private var cyrillic = true
    @AppStorage("openOnCardInsert") private var openOnCardInsert = true
    @AppStorage("keepHistory") private var keepHistory = true
    @AppStorage(Output.autoPrintKey) private var autoPrint = false
    @AppStorage(Support.autoReportKey) private var autoReport = true
    @AppStorage(SmartBox.enabledKey) private var smartBox = true
    @AppStorage(DriverSettings.key) private var publishSigning = true
    @AppStorage(Appearance.key) private var appearance = "system"
    @State private var confirmClear = false
    @State private var confirmRemove = false
    @State private var removing = false
    @State private var removeError: String?

    var body: some View {
        // Every tab keeps a tag of its own. An .id() on a tab replaces its tag (all three looked like "Opšte"),
        // and an .id() on the TabView loses the toolbar icons. The texts follow the script because this
        // body reads `cyrillic` and the tab contents are computed in it.
        let _ = cyrillic
        TabView {
            general.tabItem { Label(t("Opšte"), systemImage: "gearshape") }.tag(0)
            reading.tabItem { Label(t("Čitanje i štampa"), systemImage: "printer") }.tag(1)
            portals.tabItem { Label(t("Portali"), systemImage: "globe") }.tag(2)
            DataSettingsView().tabItem { Label(t("Podaci"), systemImage: "externaldrive") }.tag(3)
        }
        .frame(width: 520)
    }

    private var general: some View {
        Form {
            Picker(t("Pismo"), selection: $cyrillic) {
                Text(verbatim: "Ћирилица").tag(true)
                Text(verbatim: "Latinica").tag(false)
            }
            .pickerStyle(.segmented)
            .help(t("Pismo cele aplikacije, štampe, PDF-a i ugovora. Podaci sa kartice se prikazuju istim pismom."))
            Picker(t("Izgled"), selection: $appearance) {
                Text(t("Kao sistem")).tag("system")
                Text(t("Svetla")).tag("light")
                Text(t("Tamna")).tag("dark")
            }
            .pickerStyle(.segmented)
            .onChangeOf(appearance) { _, v in Appearance.apply(v) }
            .help(t("Svetla ili tamna verzija aplikacije. „Kao sistem“ prati podešavanje macOS-a."))
            Toggle(t("Otvori aplikaciju kada se ubaci kartica"), isOn: $openOnCardInsert)
                .onChangeOf(openOnCardInsert) { _, _ in CardWatcherAgent.apply() }
                .help(t("Aplikacija se sama otvori čim ubacite karticu u čitač, i kada je bila zatvorena."))
            Section {
                Toggle(t("Automatski šalji izveštaj o nepoznatom čitaču"), isOn: $autoReport)
                    .help(t("Kada macOS ne prepozna priključen čitač, šalju se samo tehnički podaci o čitaču, nikad lični podaci."))
            } footer: {
                Text(t("Pomaže nam da dodamo podršku za čitače koje još ne poznajemo.")).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button(t(removing ? "Uklanjam…" : "Ukloni aplikaciju sa ovog Mac-a…"), role: .destructive) { confirmRemove = true }
                    .disabled(removing)
                    .help(t("Briše aplikaciju, drajver za karticu, podešavanja i listu očitanih. Licencni ključ se oslobađa za drugi Mac."))
                if let e = removeError {
                    Text(t(e)).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text(t("Server dobija obaveštenje da je aplikacija uklonjena sa ovog Mac-a. Proba se ne obnavlja ponovnom instalacijom."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(t("Ukloniti aplikaciju sa ovog Mac-a?"), isPresented: $confirmRemove) {
            Button(t("Ukloni aplikaciju"), role: .destructive) { Task { await remove() } }
        } message: {
            Text(t("Briše se aplikacija (ide u Kantu), drajver za ličnu kartu u pregledačima, podešavanje Firefox-a, otvaranje pri ubacivanju kartice, podešavanja i lista očitanih. Licencni ključ se oslobađa i može se aktivirati na drugom Mac-u."))
        }
    }

    private func remove() async {
        removing = true; removeError = nil
        do {
            let outcome = try await Uninstaller.run()
            if outcome.firefoxLeft {
                let a = NSAlert()
                a.messageText = t("Aplikacija je uklonjena")
                a.informativeText = t("Podešavanje Firefox-a nije uklonjeno jer lozinka nije uneta. Ne smeta ničemu; ukloniće se ako aplikaciju instalirate i uklonite ponovo.")
                a.runModal()
            }
            NSApp.terminate(nil)
        } catch {
            removeError = error.localizedDescription
            removing = false
        }
    }

    private var reading: some View {
        Form {
            Toggle(t("Štampaj odmah po čitanju kartice"), isOn: $autoPrint)
                .disabled(!license.allows(.autoPrint))
                .help(t("Svaka ubačena kartica se štampa na podrazumevanom štampaču, bez klika i bez prozora za štampu."))
            Section {
                Toggle(t("Čuvaj listu očitanih do kraja dana"), isOn: $keepHistory)
                    .disabled(!license.allows(.history))
                    .onChangeOf(keepHistory) { _, _ in HistoryStore.save(monitor.history) }
                    .help(t("Lista ostaje i kada zatvorite aplikaciju. Na kraju dana se briše sama."))
                Button(t("Obriši listu očitanih…"), role: .destructive) { confirmClear = true }
                    .disabled(monitor.history.isEmpty)
                    .help(t("Briše sve očitane dokumente sa liste i iz ovog Mac-a."))
            } footer: {
                if !license.allows(.autoPrint) {
                    Text(t("Štampa odmah po čitanju i lista očitanih su u paketu Poslovni.")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(t("Isprazniti listu očitanih?"), isPresented: $confirmClear) {
            Button(t("Isprazni listu"), role: .destructive) { monitor.clearHistory() }
        }
    }

    private var portals: some View {
        Form {
            Section {
                Toggle(t("ePorezi bez programa SmartBox"), isOn: $smartBox)
                    .disabled(!license.allows(.ePorezi))
                    .onChangeOf(smartBox) { _, on in if on { SmartBox.shared.start(monitor: monitor) } else { SmartBox.shared.stop() } }
                    .help(t("Dok je aplikacija otvorena, ePorezi koristi ličnu kartu preko nje, bez programa SmartBox i bez Jave."))
            } footer: {
                Text(t("Prijava na eUpravu, eFakturu i ostale portale radi u svakom pregledaču, bez podešavanja. Firefox se podešava na ekranu „Prijava na portale“."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle(t("Kvalifikovani sertifikat i u drugim programima"), isOn: $publishSigning)
                    .onChangeOf(publishSigning) { _, on in DriverSettings.setPublishSigning(on) }
                    .help(t("Lične karte sa dva sertifikata: Acrobat, LibreOffice i drugi programi vide i sertifikat za kvalifikovani potpis."))
            } footer: {
                Text(t("Za kvalifikovan potpis PDF-a u Acrobat-u. Pregledači tada mogu da pitaju koji sertifikat da koriste: za prijavu izaberite onaj sa „Auth“ u imenu. Važi od sledećeg ubacivanja kartice."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}
