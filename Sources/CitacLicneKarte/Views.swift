import SwiftUI
import UserNotifications

enum Route: Hashable {
    case live, firefox, pin, signature, verify, sign, guest, contract, forms, autoType, members, vehicles, contact, license, history
    case doc(UUID)
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var monitor: CardMonitor
    @EnvironmentObject var updater: Updater
    @ObservedObject private var license = License.shared
    // Filled off the main thread: the check reads files and runs pluginkit.
    @State private var firefox = FirefoxStatus()
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var query = ""
    @State private var confirmClear = false
    /// The search field shows only when the read list no longer fits and gets a scroll bar.
    @State private var listHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    private var showSearch: Bool { listHeight > viewportHeight + 1 || !query.isEmpty }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            // Fixed part (reader and tools) on top; the read list below scrolls on its own.
            VStack(alignment: .leading, spacing: 2) {
                SidebarRow(route: .live, selection: $monitor.route) {
                    Label { Text(t("Kartica u čitaču")) } icon: { StatusDot(color: monitor.state.color) }
                }
                .help(t("Podaci sa kartice koja je u čitaču: pregled, štampa i PDF. Boja tačke pokazuje stanje čitača."))
                // Grouped by what a person wants to do, in plain words: own card, documents, work with clients.
                // Within a group, shortest name first.
                section("Moja lična karta")
                SidebarRow(route: .pin, selection: $monitor.route, locked: !license.allows(.pin)) { Label(t("Promena PIN-a"), systemImage: "key") }
                    .help(t("Promena PIN-a lične karte i broj preostalih pokušaja."))
                SidebarRow(route: .signature, selection: $monitor.route) { Label(t("Potpis u oblaku"), systemImage: "signature") }
                    .help(t("Besplatan državni potpis u oblaku (eID) i aplikacija ConsentID: kako se dobija i koristi."))
                SidebarRow(route: .firefox, selection: $monitor.route) {
                    Label(t("Prijava na portale"), systemImage: firefox.systemDriver || firefox.ready ? "checkmark.seal" : "exclamationmark.triangle")
                }
                .help(t("Prijava ličnom kartom na eUpravu, ePorezi, eFakturu i druge državne portale."))
                section("Dokumenti")
                SidebarRow(route: .contract, selection: $monitor.route, locked: !license.allows(.contracts)) { Label(t("Ugovori"), systemImage: "doc.text") }
                    .help(t("Ugovori između dve strane (kupoprodaja vozila ili stvari, zakup stana, zajam novca, priznanica): podaci sa kartica se upisuju sami."))
                SidebarRow(route: .verify, selection: $monitor.route, locked: !license.allows(.verify)) { Label(t("Proveri potpis"), systemImage: "checkmark.shield") }
                    .help(t("Proverava ko je potpisao PDF, da li potpis važi i da li je dokument menjan posle potpisa."))
                SidebarRow(route: .sign, selection: $monitor.route, locked: !license.allows(.sign)) { Label(t("Potpiši dokument"), systemImage: "square.and.pencil") }
                    .help(t("Elektronski potpis PDF-a i Word dokumenata ličnom kartom, jednim klikom."))
                section("Za firme")
                SidebarRow(route: .forms, selection: $monitor.route, locked: !license.allows(.forms)) { Label(t("Obrasci"), systemImage: "list.clipboard") }
                    .help(t("Identifikacija stranke, otkupni list, pristupnica, prijava za auto školu, sezonski i povremeni poslovi, komisiona prodaja vozila."))
                SidebarRow(route: .guest, selection: $monitor.route, locked: !license.allows(.guest)) { Label(t("Prijava gosta"), systemImage: "bed.double") }
                    .help(t("Podaci gosta poređani kao u eTurista, za prepisivanje jednim klikom po polju."))
                SidebarRow(route: .autoType, selection: $monitor.route, locked: !license.allows(.autoType)) { Label(t("Upiši u formu"), systemImage: "keyboard") }
                    .help(t("Prečica ⌃⌥V kuca podatke sa kartice u bilo koji formular, polje po polje."))
                SidebarRow(route: .vehicles, selection: $monitor.route, locked: !license.allows(.vehicles)) { Label(t("Evidencija vozila"), systemImage: "car.2") }
                    .help(t("Za auto servise, vulkanizere, perionice i tehničke preglede: vozila sa saobraćajne, dolasci, kilometraža, sledeći servis."))
                SidebarRow(route: .members, selection: $monitor.route, locked: !license.allows(.members)) { Label(t("Evidencija članova"), systemImage: "person.2") }
                    .help(t("Članovi teretana, klubova i biblioteka: upis karticom, dolasci, fotografije, pretraga i statistika."))

                if !monitor.history.isEmpty {
                    let shown = monitor.history.filter { $0.matches(query) }
                    HStack {
                        Button { monitor.route = .history } label: {
                            HStack(spacing: 3) {
                                Text(t(query.isEmpty ? "Očitano (\(monitor.history.count))" : "Pronađeno (\(shown.count))"))
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(monitor.route == .history ? Color.brand : .secondary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(t("Otvori veći pregled svih očitanih kartica"))
                        Spacer()
                        Button(t("Isprazni")) { confirmClear = true }
                            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                            .help(t("Isprazni listu očitanih"))
                    }
                    .help(t("Kartice očitane danas. Lista se briše na kraju dana."))
                    .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 2)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(shown) { d in
                                SidebarRow(route: .doc(d.id), selection: $monitor.route) {
                                    Label {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(t(d.shownName)).lineLimit(1)
                                            Text(t(d.kind.rawValue) + " · " + d.readAt.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                        }
                                    } icon: { Image(systemName: d.kind.symbol) }
                                }
                                .contextMenu {
                                    Button(t("Ukloni sa liste"), role: .destructive) { monitor.remove(d) }
                                    Button(t("Isprazni listu…"), role: .destructive) { confirmClear = true }
                                }
                            }
                        }
                        .padding(.bottom, 8)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                    }
                    .scrollIndicators(.automatic)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
                } else {
                    if !license.allows(.history) {
                        Label(t("Lista očitanih: paket Poslovni"), systemImage: "lock").font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 10).padding(.top, 14)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 10).padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(SidebarSearch(enabled: showSearch, query: $query))
            .confirmationDialog(t("Isprazniti listu očitanih?"), isPresented: $confirmClear) {
                Button(t("Isprazni listu"), role: .destructive) { monitor.clearHistory() }
            } message: {
                Text(t("Svi očitani dokumenti se brišu sa liste i iz ovog Mac-a. Ovo ne može da se vrati."))
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    VStack(spacing: 2) {
                        SidebarRow(route: .license, selection: $monitor.route) {
                            Label { Text(t(license.status)).lineLimit(1).foregroundStyle(license.statusColor ?? Color.primary) } icon: {
                                Image(systemName: license.package != nil ? "checkmark.seal" : license.inTrial ? "clock" : "lock.open")
                                    .foregroundStyle(license.statusColor ?? Color.secondary)
                            }
                        }
                        .help(t("Proba, paketi i licencni ključ."))
                        SidebarRow(route: .contact, selection: $monitor.route) { Label(t("Predlog ili poruka"), systemImage: "envelope") }
                            .help(t("Pišite nam: predlog nove funkcije, problem ili pitanje. Stiže direktno autoru aplikacije."))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    Divider()
                    UpdateFooter().padding(.horizontal, 14).padding(.vertical, 10)
                }
                // Opaque bar, so rows scrolling underneath do not show through
                .background(.bar)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            Group {
                switch monitor.route ?? .live {
                case .live: LiveView()
                case .firefox: FirefoxView(status: $firefox)
                case .pin: PinView().requires(.pin)
                case .signature: SignatureView()
                case .verify: VerifyView().requires(.verify)
                case .sign: SignPDFView().requires(.sign)
                case .guest: GuestView().requires(.guest)
                case .contract: ContractView().requires(.contracts)
                case .forms: ContractView(business: true).requires(.forms)
                case .autoType: AutoTypeView().requires(.autoType)
                case .members: MembersView().requires(.members)
                case .vehicles: VehiclesView().requires(.vehicles)
                case .contact: ContactView()
                case .license: LicenseView()
                case .history: HistoryView().requires(.history)
                case .doc(let id):
                    if let d = monitor.history.first(where: { $0.id == id }) { DocumentView(doc: d, fromHistory: true) }
                    else { LiveView() }
                }
            }
            .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
            // The window title follows the chosen script (the scene title stays Latin)
            .navigationTitle("eIsprava")
        }
        .task {
            await license.refresh()
            AutoType.shared.start(monitor: monitor)
            if !CommandLine.arguments.contains("--demo") && license.allows(.ePorezi) { SmartBox.shared.start(monitor: monitor) }
            firefox = await FirefoxStatus.checkInBackground()
            if CommandLine.arguments.contains("--show-login") { monitor.route = .firefox }  // screenshots
            if CommandLine.arguments.contains("--show-signature") { monitor.route = .signature }
            if CommandLine.arguments.contains("--show-verify") { monitor.route = .verify }
            if CommandLine.arguments.contains("--show-sign") { monitor.route = .sign }
            if CommandLine.arguments.contains("--show-guest") { monitor.route = .guest }
            if CommandLine.arguments.contains("--show-contract") { monitor.route = .contract }
            if CommandLine.arguments.contains("--show-forms") { monitor.route = .forms }
            if CommandLine.arguments.contains("--show-autotype") { monitor.route = .autoType }
            if CommandLine.arguments.contains("--show-members") { monitor.route = .members }
            if CommandLine.arguments.contains("--show-vehicles") { monitor.route = .vehicles }
            if CommandLine.arguments.contains("--show-contact") { monitor.route = .contact }
            if CommandLine.arguments.contains("--show-license") { monitor.route = .license }
            if CommandLine.arguments.contains("--show-history") { monitor.route = .history }
            await updater.checkIfStale()
            // --auto-update: runs the same update as the Ažuriraj button (used to test updates)
            if CommandLine.arguments.contains("--auto-update"), case .available = updater.state {
                await updater.update()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                firefox = await FirefoxStatus.checkInBackground()
                await updater.checkIfStale()
            }
        }
    }
}

extension RootView {
    func section(_ title: String) -> some View {
        Text(t(title)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 2)
    }
}

/// Search for the read list, attached only while it is needed.
struct SidebarSearch: ViewModifier {
    let enabled: Bool
    @Binding var query: String
    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $query, placement: .sidebar, prompt: t("Pretraži očitane"))
        } else {
            content
        }
    }
}

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .overlay(Circle().stroke(color.opacity(0.35), lineWidth: 3))
            .frame(width: 16)
    }
}

/// Pinned to the bottom of the sidebar. Always two lines high, whatever the state,
/// so the sidebar never has to grow (a taller footer slid under the window edge).
struct UpdateFooter: View {
    @EnvironmentObject var updater: Updater
    @State private var showNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            status.font(.caption).lineLimit(1)
            actions.controlSize(.small)
        }
        .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46, alignment: .leading)
        .help(t("Verzija \(Repo.version)"))
    }

    @ViewBuilder private var status: some View {
        switch updater.state {
        case .idle:
            Text(t("Verzija \(Repo.version)")).foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(t("Proveravam na GitHub-u…")) }.foregroundStyle(.secondary)
        case .upToDate:
            Label(t("Najnovija verzija (\(Repo.version))"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .available(let v, _):
            Label(t("Nova verzija \(v)"), systemImage: "arrow.down.circle.fill").fontWeight(.semibold).foregroundStyle(.blue)
        case .updating:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(t("Instaliram novu verziju…")) }
        case .failed(let msg):
            Label(t("Provera nije uspela"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(t(msg))
        }
    }

    @ViewBuilder private var actions: some View {
        switch updater.state {
        case .available(let v, let notes):
            HStack(spacing: 8) {
                Button(t("Ažuriraj")) { Task { await updater.update() } }.buttonStyle(SoftButtonStyle(prominent: true))
                    .help(t("Preuzima i instalira novu verziju. Aplikacija se posle toga sama ponovo otvori."))
                if !notes.isEmpty {
                    Button(t("Šta je novo")) { showNotes = true }.buttonStyle(.link)
                        .popover(isPresented: $showNotes, arrowEdge: .trailing) { ReleaseNotes(version: v, notes: notes) }
                }
            }
        case .updating, .checking:
            Button(t("Proveri ažuriranja")) {}.buttonStyle(SoftButtonStyle()).disabled(true)
        default:
            HStack(spacing: 6) {
                Button { Task { await updater.check(manual: true) } } label: {
                    Label(t("Proveri ažuriranja"), systemImage: "arrow.triangle.2.circlepath")
                }.buttonStyle(SoftButtonStyle())
                    .help(t("Proverava da li na GitHub-u postoji nova verzija aplikacije."))
                SettingsButton { Image(systemName: "gearshape") }
                    .buttonStyle(SoftButtonStyle())
                    .help(t("Podešavanja: pismo, štampa, lista očitanih, ePorezi (Cmd + zarez)."))
            }
        }
    }
}

struct ReleaseNotes: View {
    let version: String
    let notes: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t("Šta je novo u verziji \(version)")).font(.headline)
            ScrollView {
                Text((try? AttributedString(markdown: t(notes), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t(notes)))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(maxHeight: 260)
        }
        .padding(16).frame(width: 340)
    }
}

extension ReaderState {
    var color: Color {
        switch self {
        case .noReader: return .gray
        case .waitingForCard: return .orange
        case .reading: return .blue
        case .read: return .green
        case .unreadableCard, .failed: return .red
        }
    }
}

extension DocumentKind {
    var symbol: String {
        switch self {
        case .medical: return "cross.case"
        case .vehicle: return "car"
        default: return "person.text.rectangle"
        }
    }
}

// MARK: - Live reader screen

struct LiveView: View {
    @EnvironmentObject var monitor: CardMonitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch monitor.state {
            case .read:
                if let d = monitor.current { DocumentView(doc: d, fromHistory: false) }
            case .noReader:
                Prompt(symbol: "cable.connector.horizontal", tint: .secondary,
                       title: "Priključite čitač kartica",
                       text: "Čitač ide u USB priključak. macOS ga prepoznaje sam, poseban drajver nije potreban.",
                       secondary: ("Čitač je priključen, ali se ne vidi", report))
            case .waitingForCard:
                Prompt(symbol: "creditcard", tint: .orange, pulse: true,
                       title: "Ubacite karticu u čitač",
                       text: "Lična karta, zdravstvena knjižica ili saobraćajna dozvola, čipom prema čitaču. Čitanje počinje samo.",
                       footnote: "Čitač: \(verbatim(monitor.readerName))")
            case .reading(let step):
                ReadingProgress(step: step)
            case .unreadableCard:
                Prompt(symbol: "exclamationmark.triangle", tint: .orange,
                       title: "Kartica ne odgovara",
                       text: "Izvadite karticu, proverite da je okrenuta čipom prema čitaču i ubacite je ponovo.",
                       footnote: autoNote, secondary: ("Pošalji izveštaj", report))
            case .failed(let msg):
                Prompt(symbol: "xmark.octagon", tint: .red, title: "Čitanje nije uspelo", text: msg, footnote: autoNote,
                       action: ("Pokušaj ponovo", { monitor.readNow() }), secondary: ("Pošalji izveštaj", report))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: monitor.state)
    }

    private var autoNote: String? {
        Support.autoReportOn ? "Kada macOS ne prepozna čitač, tehnički podaci o čitaču se šalju automatski, bez ličnih podataka, da bismo dodali podršku." : nil
    }

    /// Opens the contact form as a reader/card report; technical data is attached when sending.
    private func report() {
        ContactDraft.shared.report = true
        if ContactDraft.shared.text.isEmpty {
            ContactDraft.shared.text = t("Čitač ili kartica ne radi. Čitač (proizvođač i model): ")
        }
        monitor.route = .contact
    }
}

struct Prompt: View {
    let symbol: String
    var tint: Color = .accentColor
    var pulse = false
    let title: String
    let text: String
    var footnote: String? = nil
    var action: (String, () -> Void)? = nil
    var secondary: (String, () -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(tint)
                .pulseEffect(pulse)
                .frame(width: 104, height: 104)
                .background(Circle().fill(tint.opacity(0.1)))
                .padding(.bottom, 6)
            Text(t(title)).font(.title2.weight(.semibold))
            Text(t(text)).font(.body).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            if action != nil || secondary != nil {
                HStack(spacing: 10) {
                    if let action { Button(t(action.0), action: action.1).buttonStyle(SoftButtonStyle(prominent: true)) }
                    if let secondary { Button(t(secondary.0), action: secondary.1).buttonStyle(SoftButtonStyle()) }
                }
                .padding(.top, 6)
            }
            if let footnote { Text(t(footnote)).font(.caption).foregroundStyle(.tertiary).padding(.top, 10) }
        }
        .padding(40)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

struct ReadingProgress: View {
    let step: ReadStep
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("Čitam karticu")).font(.title2.weight(.semibold))
            Text(t("Ne vadite karticu dok čitanje traje.")).foregroundStyle(.secondary).padding(.bottom, 6)
            ForEach(ReadStep.allCases, id: \.self) { s in
                HStack(spacing: 10) {
                    Group {
                        if s.rawValue < step.rawValue {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else if s == step {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "circle").foregroundStyle(.quaternary)
                        }
                    }
                    .frame(width: 18)
                    Text(t(s.title)).foregroundStyle(s.rawValue > step.rawValue ? .secondary : .primary)
                }
                .font(.body)
            }
        }
        .frame(width: 300, alignment: .leading)
        .padding(40)
        .transition(.opacity)
    }
}

// MARK: - Document

struct DocumentView: View {
    let doc: CardDocument
    let fromHistory: Bool
    @EnvironmentObject var monitor: CardMonitor
    @AppStorage(Script.key) private var cyrillic = true
    @AppStorage(Output.autoPrintKey) private var autoPrint = false
    @State private var copied: String?
    @State private var showGuide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                VStack(alignment: .leading, spacing: 10) {
                    actions
                    if !fromHistory && License.shared.allows(.autoPrint) {
                        Toggle(t("Štampaj odmah po čitanju kartice"), isOn: $autoPrint)
                            .toggleStyle(.checkbox).foregroundStyle(.secondary)
                            .help(t("Svaka ubačena kartica se štampa na podrazumevanom štampaču, bez klika i bez prozora za štampu."))
                    }
                }
                if doc.kind == .medical { medicalNote }
                if doc.kind == .vehicle { vehicleNote.sheet(isPresented: $showGuide) { OwnershipGuide() } }
                if doc.kind != .medical && doc.kind != .vehicle,
                   doc.loginCertificate != nil || pinTries != nil {
                    CertificatePanel(doc: doc, pinTries: pinTries)
                }
                ForEach(doc.groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t(g.title)).font(.headline)
                        VStack(spacing: 0) {
                            ForEach(Array(g.fields.enumerated()), id: \.element) { i, f in
                                if i > 0 { Divider().padding(.leading, 12) }
                                FieldRow(field: f, copied: $copied)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10).fill(.panelFill))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
                    }
                }
                Text(t("Kliknite na podatak da ga kopirate.")).font(.caption).foregroundStyle(.tertiary)
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .transition(.opacity)
    }

    /// PIN counter of the card in the reader, also when this card is opened from the read list.
    private var pinTries: Int? {
        guard let c = monitor.current, c.kind == doc.kind, c.personalNumber == doc.personalNumber else { return nil }
        return monitor.pinTries
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            Group {
                if let p = doc.photo, let img = NSImage(data: p) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: doc.kind.symbol).font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary.opacity(0.4))
                }
            }
            .frame(width: 96, height: 128)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator, lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 6) {
                Text(t(doc.kind.rawValue.uppercased())).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Text(t(doc.shownName)).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    .textSelection(.enabled)
                if !doc.personalNumber.isEmpty {
                    Text(t(doc.personalNumber)).font(.body.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
                }
                ValidityChip(doc: doc).padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    /// Full labels when they fit; in a narrow window the secondary buttons become icons
    /// (name on hover) instead of truncated labels.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            actionRow(compact: false)
            actionRow(compact: true)
        }
        .controlSize(.large)
    }

    private func actionRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 10) {
            Button { Output.print(doc, cyrillic: cyrillic) } label: { Label(t("Štampaj"), systemImage: "printer") }
                .buttonStyle(SoftButtonStyle(prominent: true)).keyboardShortcut("p").fixedSize()
                .help(t("Štampa podatke sa kartice na jednoj strani (Cmd + P)."))
            Button { Output.save(Output.pdf(doc, cyrillic: cyrillic), name: doc.fileName, type: "pdf") } label: {
                Label(t("Sačuvaj PDF"), systemImage: "arrow.down.doc")
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .buttonStyle(SoftButtonStyle()).keyboardShortcut("s").fixedSize().help(t("Sačuvaj PDF"))
            Button {
                let text = t(doc.groups.flatMap(\.fields).map { "\($0.label): \($0.value)" }.joined(separator: "\n"))
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = "__all"
            } label: {
                Label(t(copied == "__all" ? "Kopirano" : "Kopiraj sve"), systemImage: copied == "__all" ? "checkmark" : "doc.on.doc")
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .buttonStyle(SoftButtonStyle()).fixedSize().help(t("Kopiraj sve podatke"))
            Spacer(minLength: compact ? 8 : 16)
            if fromHistory {
                Button(role: .destructive) { monitor.remove(doc); monitor.route = .live } label: { Image(systemName: "trash") }
                    .buttonStyle(SoftButtonStyle()).fixedSize().help(t("Ukloni sa liste"))
            }
        }
    }

    private var medicalNote: some View {
        let field = { (label: String) in doc.groups.flatMap(\.fields).first { $0.label == label }?.value ?? "" }
        let card = field("Broj zdravstvene kartice"), lbo = field("LBO")
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 8) {
                Text(t("Datum overe na kartici se ne menja kada se knjižica overi. Tačan datum proverite na sajtu RFZO-a: „Провера валидности здравствене исправе“, uz broj kartice (КЗО) i LBO."))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(t("Otvori proveru na rfzo.rs")) { NSWorkspace.shared.open(URL(string: "https://rfzo.rs/dobrodosli2")!) }
                        .buttonStyle(SoftButtonStyle(prominent: true))
                        .help(t("Otvara stranicu RFZO-a na kojoj se proverava da li je knjižica overena."))
                    Button(t("Kopiraj broj kartice")) { copy(card) }.buttonStyle(SoftButtonStyle()).disabled(card.isEmpty)
                        .help(t("Kopira broj zdravstvene kartice, za lepljenje na stranici RFZO-a."))
                    Button(t("Kopiraj LBO")) { copy(lbo) }.buttonStyle(SoftButtonStyle()).disabled(lbo.isEmpty)
                        .help(t("Kopira lični broj osiguranika (LBO)."))
                }
            }
        }
        .font(.callout)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.blue.opacity(0.08)))
    }

    /// What to do next with a saobraćajna: a contract with the vehicle already filled in, and where its validity really is.
    /// The saobraćajna's tools in three groups: the registration date, selling the vehicle, the shop's work.
    private var vehicleNote: some View {
        VStack(alignment: .leading, spacing: 14) {
            noteSection("Registracija", "calendar.badge.clock") { RegistrationRow(doc: doc) }
            Divider()
            noteSection("Prodaja vozila", "car.side") {
                HStack(spacing: 8) {
                    Button(t("Ugovor o kupoprodaji")) { open(ContractTemplate.vehicleSale, route: .contract) }
                        .buttonStyle(SoftButtonStyle(prominent: true))
                        .help(t("Otvara ugovor sa podacima ovog vozila. Zatim ubacite lične karte prodavca i kupca."))
                    Button(t("Komisiona prodaja")) { open(ContractTemplate.consignment, route: .forms) }
                        .buttonStyle(SoftButtonStyle())
                        .help(t("Obrazac za auto plac: vlasnik daje vozilo na prodaju."))
                    Button(t("Proveri zalogu")) { PledgeCheck.open(vin: doc.value("Broj šasije")) }.buttonStyle(SoftButtonStyle())
                        .help(t(PledgeCheck.help))
                    Button(t("Promena vlasnika")) { showGuide = true }.buttonStyle(SoftButtonStyle())
                        .help(t("Šta prodavac i kupac rade pre i posle potpisivanja: zaloga, overa, porez, osiguranje i MUP."))
                }
            }
            Divider()
            noteSection("Servis i perionica", "wrench.and.screwdriver") {
                HStack(spacing: 8) {
                    Button(t("Radni nalog")) { WorkOrder.open(doc, monitor: monitor) }.buttonStyle(SoftButtonStyle())
                        .help(t("Radni nalog sa podacima ovog vozila, spreman za štampu."))
                    Button(t("Evidencija vozila")) { monitor.route = .vehicles }.buttonStyle(SoftButtonStyle())
                        .help(t("Upis vozila, dolasci, sledeći servis i spisak vlasnika koje treba pozvati."))
                    Button(t("Kopiraj broj šasije")) { copy(doc.value("Broj šasije")) }.buttonStyle(SoftButtonStyle())
                        .disabled(doc.value("Broj šasije").isEmpty)
                        .help(t("Broj šasije (VIN) za katalog delova, osiguranje ili proveru istorije vozila."))
                }
            }
        }
        .font(.callout)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.panelFill))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator.opacity(0.6), lineWidth: 0.5))
    }

    private func noteSection<C: View>(_ title: String, _ symbol: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(t(title), systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }

    private func open(_ template: ContractTemplate, route: Route) {
        ContractDraft.shared.start(template)
        ContractDraft.shared.take(doc)
        monitor.route = route
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

struct FieldRow: View {
    let field: Field
    @Binding var copied: String?
    @State private var hover = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Script.value(field), forType: .string)
            copied = field.label
            Task { try? await Task.sleep(for: .seconds(1.4)); if copied == field.label { copied = nil } }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(t(field.label)).foregroundStyle(.secondary).frame(width: 190, alignment: .leading)
                Text(Script.value(field)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                Image(systemName: copied == field.label ? "checkmark" : "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(copied == field.label ? .green : .secondary)
                    .opacity(hover || copied == field.label ? 1 : 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
            .background(hover ? Color.primary.opacity(0.04) : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .help(t("Kopiraj"))
    }
}

struct ValidityChip: View {
    let doc: CardDocument
    var body: some View {
        let (text, color): (String, Color) = {
            // A vehicle card does not expire in practice; the registration sticker does, and it is not on the chip.
            if doc.kind == .vehicle {
                return doc.expiry == VehicleCard.noEnd ? ("Saobraćajna bez roka važenja", .green) : ("Na kartici: važi do \(doc.expiry)", .secondary)
            }
            guard let days = doc.daysLeft else { return ("Važi do: \(doc.expiry)", .secondary) }
            if days < 0 { return ("Istekla \(doc.expiry)", .red) }
            if days <= 60 { return ("Ističe za \(days) \(days == 1 ? "dan" : "dana") (\(doc.expiry))", .orange) }
            return ("Važi do \(doc.expiry)", .green)
        }()
        Label(t(text), systemImage: color == .green ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.callout.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.12)))
            .help(doc.kind == .vehicle ? t("Saobraćajna dozvola ne mora da se menja kada istekne datum na njoj. Do kada važi registracija piše na registracionoj nalepnici i potvrdi o registraciji, ne na čipu.") : "")
    }
}

// MARK: - Certificate and PIN status (ID cards)

/// Expiry of the chip certificate and the PIN counter, with what to do before it is too late.
/// A certificate that expires cannot be renewed from home, and a blocked PIN needs a visit to the police.
struct CertificatePanel: View {
    let doc: CardDocument
    let pinTries: Int?
    @State private var reminder: String?
    @State private var reminderError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("Prijava na eUpravu")).font(.headline)
            VStack(alignment: .leading, spacing: 0) {
                if let c = doc.loginCertificate { certRow(c) }
                if let c = doc.loginCertificate, pinTries != nil { Divider().padding(.leading, 12) }
                if let n = pinTries { pinRow(n) }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(.panelFill))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
        }
        .task(id: doc.loginCertificate?.notAfter) { await loadReminder() }
    }

    private func certRow(_ c: CertInfo) -> some View {
        let days = c.daysLeft
        let (text, color, note): (String, Color, String?) =
            days < 0 ? ("Istekao \(c.expiryText)", .red,
                        "Prijava ličnom kartom ne radi dok se ne upiše nov sertifikat. Upisuje se u policijskoj upravi, na šalteru za lične karte.")
            : days <= 30 ? ("Ističe za \(days) \(days == 1 ? "dan" : "dana") (\(c.expiryText))", .orange,
                            "Produžite ga pre isteka, u policijskoj upravi na šalteru za lične karte. Posle isteka ne može da se obnovi od kuće.")
            : ("Važi do \(c.expiryText)", .green, nil)
        return row(icon: "checkmark.seal", title: "Sertifikat na čipu") {
            Text(t(text)).foregroundStyle(color).fontWeight(color == .green ? .regular : .semibold)
            if let note { Text(t(note)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if days >= 0 && License.shared.allows(.reminder) {
                if let reminder {
                    Label(t(reminder), systemImage: "bell.fill").font(.callout).foregroundStyle(.secondary)
                } else {
                    Button { Task { await setReminder(c) } } label: { Label(t("Podseti me pre isteka"), systemImage: "bell") }
                        .buttonStyle(SoftButtonStyle()).controlSize(.small)
                        .help(t("macOS vas obaveštava 30 i 7 dana pre isteka sertifikata, i kada je aplikacija zatvorena."))
                }
                if let reminderError { Text(t(reminderError)).font(.callout).foregroundStyle(.orange) }
            }
        }
    }

    private func pinRow(_ n: Int) -> some View {
        let (text, color, note): (String, Color, String?) = switch n {
        case 0: ("PIN je zaključan", .red, "Otključava se u policijskoj upravi, na šalteru za lične karte.")
        case 1: ("Preostao je 1 pokušaj od 3", .orange,
                 "Još jedan pogrešan unos zaključava PIN. Prijava u Safari-ju, Chrome-u i Brave-u zato ne šalje PIN, da se kartica ne bi zaključala greškom. Ako ste sigurni u PIN, promenite ga u „Promena PIN-a“: tačan unos vraća brojač na 3.")
        case 2: ("Preostala su 2 pokušaja od 3", .orange,
                 "PIN je jednom unet pogrešno. Tačan unos vraća brojač na 3.")
        default: ("Preostalo pokušaja: 3 od 3", .secondary, nil)
        }
        return row(icon: n == 3 ? "lock.open" : "exclamationmark.lock", title: "PIN") {
            Text(t(text)).foregroundStyle(color).fontWeight(color == .secondary ? .regular : .semibold)
            if let note { Text(t(note)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func row<C: View>(icon: String, title: String, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label(t(title), systemImage: icon).foregroundStyle(.secondary).frame(width: 190, alignment: .leading)
            VStack(alignment: .leading, spacing: 6, content: content).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    // MARK: Reminder (local notifications, kept by macOS even when the app is closed)

    private func reminderID(_ c: CertInfo, _ days: Int) -> String {
        "cert-expiry-\(Int(c.notAfter.timeIntervalSince1970))-\(days)"
    }

    /// UNUserNotificationCenter throws outside an .app bundle (debug builds).
    private var canNotify: Bool { Bundle.main.bundleIdentifier != nil }

    private func loadReminder() async {
        guard canNotify, let c = doc.loginCertificate else { return }
        let ids = Set(await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier))
        reminder = [30, 7].contains { ids.contains(reminderID(c, $0)) } ? "Podsetnik je uključen (30 i 7 dana pre isteka)" : nil
    }

    private func setReminder(_ c: CertInfo) async {
        guard canNotify else { return }
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            reminderError = "Obaveštenja su isključena. Uključite ih u System Settings › Notifications › eIsprava."
            return
        }
        reminderError = nil
        for days in [30, 7] {
            guard let day = Calendar.current.date(byAdding: .day, value: -days, to: c.notAfter), day > Date() else { continue }
            var when = Calendar.current.dateComponents([.year, .month, .day], from: day)
            when.hour = 10
            let content = UNMutableNotificationContent()
            content.title = t("Sertifikat na ličnoj karti ističe za \(days) dana")
            content.body = t("\(doc.fullName): sertifikat za eUpravu važi do \(c.expiryText). Produžite ga u policijskoj upravi pre isteka.")
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: reminderID(c, days), content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
        await loadReminder()
        if reminder == nil { reminder = "Sertifikat ističe za manje od 7 dana. Produžite ga što pre." }
    }
}

// MARK: - Firefox / eUprava

struct FirefoxView: View {
    @EnvironmentObject var monitor: CardMonitor
    @Binding var status: FirefoxStatus
    @State private var safariName = CertificateAutoSelect.safariCardName
    private var ePorezi: some View { EPoreziSection() }
    @State private var switching = false
    @State private var working = false
    @State private var message: (String, Bool)?
    @AppStorage("autoSelectOff") private var autoSelectOff = false
    @State private var autoSelectNote: String?
    @State private var showFirefox = false

    private let portals = [
        ("eUprava", "Usluge elektronske uprave", "https://euprava.gov.rs"),
        ("ePorezi", "Poreska uprava", "https://eporezi.purs.gov.rs"),
        ("eFaktura (SEF)", "Elektronske fakture", "https://efaktura.mfin.gov.rs/login"),
        ("eID", "Nalog za prijavu", "https://eid.gov.rs"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Prijava ličnom kartom")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Prijava radi u svakom pregledaču: Safari, Chrome, Brave, Edge i Firefox. Kada portal zatraži PIN, pojavi se prozor za unos."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                Panel {
                    CheckRow(ok: status.systemDriver, title: "Sistemski drajver za ličnu kartu (Safari, Chrome, Brave, Edge)")
                    Text(t("Preporuka: Safari, Chrome ili Brave. Rade odmah, bez lozinke i dodatnog podešavanja. Firefox ne koristi sistemski drajver, nego svoj modul, pa se podešava posebno (dole, „Firefox (opciono)“)."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 44).padding(.trailing, 14).padding(.bottom, 12)
                    Divider().padding(.leading, 44)
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: Binding(get: { !autoSelectOff }, set: { on in
                            autoSelectOff = !on
                            autoSelectNote = nil
                            Task {
                                if on {
                                    if !(await CertificateAutoSelect.enableInBackground()) {
                                        autoSelectNote = "Uključeno. Primeniće se čim ubacite ličnu kartu."
                                    }
                                } else {
                                    await Task.detached { CertificateAutoSelect.disable() }.value
                                }
                            }
                        })) {
                            Text(t("Bez prozora za izbor sertifikata")).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch)
                        Text(t(autoSelectNote ?? "Pregledač odmah koristi sertifikat sa lične karte i traži samo PIN. Posle promene zatvorite pregledač (Cmd + Q) i otvorite ga ponovo."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !autoSelectOff { safariCard }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(t("Otvori portal")).font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(portals, id: \.0) { p in
                            Button { NSWorkspace.shared.open(URL(string: p.2)!) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t(p.0)).font(.body.weight(.semibold))
                                    Text(t(p.1)).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                .padding(12)
                            }
                            .buttonStyle(CardButtonStyle())
                            .help(t("Otvara portal u podrazumevanom pregledaču."))
                        }
                    }
                    Text(t("Portal se otvara u vašem podrazumevanom pregledaču.")).font(.caption).foregroundStyle(.tertiary)
                }

                ePorezi

                VStack(alignment: .leading, spacing: 8) {
                    Text(t("Kako se prijavljujete")).font(.headline)
                    ForEach(Array([
                        "Ubacite ličnu kartu u čitač.",
                        "Na portalu izaberite prijavu kvalifikovanim elektronskim sertifikatom.",
                        "Unesite PIN lične karte u prozor koji se pojavi.",
                    ].enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(t("\(i + 1)")).font(.callout.weight(.semibold).monospacedDigit())
                                .frame(width: 22, height: 22).background(Circle().fill(.quaternary))
                            Text(t(s)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // The whole row opens and closes the Firefox section, not only the arrow.
                Button { withAnimation(.easeOut(duration: 0.3)) { showFirefox.toggle() } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showFirefox ? 90 : 0))
                        Text(t("Firefox (opciono)")).font(.headline)
                        Spacer()
                        Text(t(status.ready ? "Podešen" : "Nije podešen")).font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8).padding(.horizontal, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverRow()
                .help(t("Podešavanje Firefox-a, potrebno samo ako se prijavljujete iz Firefox-a."))
                if showFirefox {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(t("Firefox ne koristi drajver sistema, nego svoj modul. Potreban je samo ako se prijavljujete iz Firefox-a."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Panel {
                            CheckRow(ok: status.firefox, title: "Firefox je instaliran")
                            Divider().padding(.leading, 44)
                            CheckRow(ok: status.module, title: "Modul za ličnu kartu je instaliran")
                            Divider().padding(.leading, 44)
                            CheckRow(ok: status.policy, title: "Firefox koristi ličnu kartu")
                        }
                        if !status.ready || working {
                            HStack(spacing: 12) {
                                Button(t(working ? "Podešavam…" : "Podesi Firefox")) { Task { await setup() } }
                                    .buttonStyle(SoftButtonStyle(prominent: true)).disabled(working)
                                    .help(t("Instalira modul za ličnu kartu u Firefox. macOS traži lozinku ovog Mac-a."))
                                if working { ProgressView().controlSize(.small) }
                            }
                            Text(t("macOS traži lozinku ovog Mac-a, jer se podešavanje upisuje za sve korisnike."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let (m, ok) = message {
                            Label(t(m), systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(ok ? .green : .orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, -6)
                    .transition(.opacity)
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    /// Safari remembers one card (the owner's), so reading clients' cards never touches the keychain.
    @ViewBuilder private var safariCard: some View {
        let inReader = monitor.current?.loginCertificate
        let other = inReader.map { !CertificateAutoSelect.isSafariCard($0.der) } ?? false
        if safariName != nil || other {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "safari").foregroundStyle(.secondary)
                Text(t(safariName.map { "Safari koristi ličnu kartu: \($0)." } ?? "Safari još nema izabranu ličnu kartu."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if other, let name = monitor.current?.fullName {
                    Button(t(switching ? "Menjam…" : "Koristi karticu: \(name)")) {
                        switching = true
                        Task {
                            await CertificateAutoSelect.enableInBackground(owner: true)
                            safariName = CertificateAutoSelect.safariCardName
                            switching = false
                        }
                    }
                    .buttonStyle(SoftButtonStyle()).controlSize(.small).disabled(switching)
                    .help(t("Safari će za prijavu koristiti ovu ličnu kartu. Kartice drugih ljudi koje čitate ne menjaju ovaj izbor."))
                }
            }
            .padding(.top, 4)
        }
    }

    private func setup() async {
        working = true
        message = nil
        let r = await FirefoxSetup.run()
        working = false
        status = await FirefoxStatus.checkInBackground()
        switch r {
        case .success:
            message = status.ready ? ("Firefox je spreman. Ako je bio otvoren, zatvorite ga (Cmd + Q) i otvorite ponovo.", true)
                                   : ("Podešavanje je završeno, ali provera i dalje ne prolazi. Pokušajte ponovo.", false)
        case .failure(let e):
            message = (e.localizedDescription, false)
        }
    }
}

/// Rounded group background used on the login screen.
/// ePorezi status: the app stands in for the SmartBox program while it is open.
private struct EPoreziSection: View {
    @ObservedObject private var box = SmartBox.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t("ePorezi bez programa SmartBox")).font(.headline)
                Spacer()
                Label(t(box.port == nil ? "Isključeno" : "Uključeno"), systemImage: box.port == nil ? "pause.circle" : "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(box.port == nil ? Color.secondary : Color.green)
            }
            Text(t(!License.shared.allows(.ePorezi) ? "Ova funkcija je u paketu Lični. Bez nje ePorezi i dalje radi sa programom SmartBox."
                   : box.port == nil
                   ? "Uključuje se u Podešavanjima (Cmd + zarez). Tada ePorezi koristi ličnu kartu preko ove aplikacije, bez programa SmartBox i bez Jave."
                   : "Dok je aplikacija otvorena, ePorezi koristi ličnu kartu preko nje: prijava i potpis poreskih prijava, bez programa SmartBox. PIN unosite na stranici ePorezi. Ako polje za PIN na stranici ostavite prazno, aplikacija ga traži u svom prozoru, pa PIN ne prolazi kroz stranicu. Aplikacija nikad ne koristi poslednji pokušaj."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let e = box.lastEvent {
                Label(t(e), systemImage: "info.circle").font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Button { NSWorkspace.shared.open(URL(string: "https://eporezi.purs.gov.rs")!) } label: { Label(t("Otvori ePorezi"), systemImage: "safari") }
                .buttonStyle(SoftButtonStyle())
                .help(t("Otvara portal Poreske uprave. Prijava ide ličnom kartom preko ove aplikacije."))
        }
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 12).fill(.panelFill))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator.opacity(0.6), lineWidth: 0.5))
    }
}

struct CheckRow: View {
    let ok: Bool
    let title: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3).foregroundStyle(ok ? .green : .secondary).frame(width: 20)
            Text(t(title))
            Spacer()
            Text(t(ok ? "Spremno" : "Nije podešeno")).font(.callout).foregroundStyle(ok ? Color.secondary : Color.orange)
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
    }
}

/// Capsule button with a soft hover: the fill brightens, a faint shadow lifts it,
/// press scales to 0.97. Hover eases over 0.3 s, press reacts in 0.12 s.
struct SoftButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration, prominent: prominent) }

    private struct Styled: View {
        let configuration: Configuration
        let prominent: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(Capsule().fill(prominent ? AnyShapeStyle(Color.brand.opacity(hover ? 1 : 0.88))
                                                     : AnyShapeStyle(Color.primary.opacity(hover ? 0.13 : 0.07))))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(hover ? 0.16 : 0.06), lineWidth: 0.5))
                .shadow(color: .black.opacity(hover && enabled ? 0.16 : 0), radius: hover ? 6 : 0, y: hover ? 2 : 0)
                .scaleEffect(configuration.isPressed ? 0.97 : (hover && !reduceMotion ? 1.02 : 1))
                .opacity(enabled ? 1 : 0.45)
                .contentShape(Capsule())
                .onHover { hover = $0 && enabled }
                .animation(.easeOut(duration: 0.3), value: hover)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Tile button (portals): border and fill light up on hover, slight lift.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }

    private struct Styled: View {
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(hover ? 0.09 : 0.05)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(hover ? Color.brand.opacity(0.7) : Color.primary.opacity(0.1), lineWidth: hover ? 1 : 0.5))
                .shadow(color: .black.opacity(hover ? 0.14 : 0), radius: hover ? 8 : 0, y: hover ? 3 : 0)
                .offset(y: hover && !reduceMotion ? -1.5 : 0)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.3), value: hover)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

// MARK: - PIN

struct PinView: View {
    @EnvironmentObject var monitor: CardMonitor
    @State private var tries: Int?
    @State private var old = ""
    @State private var new = ""
    @State private var repeatNew = ""
    @State private var working = false
    @State private var message: (String, Bool)?

    private var newError: String? {
        if new.isEmpty { return nil }
        if !CardReader.validPIN(new) { return "Novi PIN mora imati od 4 do 8 cifara." }
        if !repeatNew.isEmpty && repeatNew != new { return "Ponovljeni PIN se ne poklapa." }
        return nil
    }
    private var canSubmit: Bool {
        CardReader.validPIN(old) && CardReader.validPIN(new) && new == repeatNew && !working && (tries ?? 1) > 0
    }
    private var cardPresent: Bool {
        switch monitor.state { case .read, .reading: return true; default: return false }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Promena PIN-a")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("PIN lične karte se koristi za prijavu na eUpravu i eFakturu. Važi za karte izdate od 2014."))
                        .foregroundStyle(.secondary)
                }
                if !cardPresent {
                    Label(t("Ubacite ličnu kartu u čitač."), systemImage: "creditcard").foregroundStyle(.orange)
                } else {
                    if let tries {
                        Label(t(tries == 0 ? "PIN je zaključan." : "Preostalo pokušaja: \(tries) od 3"),
                              systemImage: tries == 3 ? "lock.open" : "exclamationmark.lock")
                            .foregroundStyle(tries == 3 ? Color.secondary : tries == 0 ? Color.red : Color.orange)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        pinField("Trenutni PIN", $old)
                        pinField("Novi PIN", $new)
                        pinField("Ponovite novi PIN", $repeatNew)
                        if let e = newError { Text(t(e)).font(.callout).foregroundStyle(.orange) }
                    }
                    .frame(maxWidth: 320)
                    HStack(spacing: 12) {
                        Button(t("Promeni PIN")) { Task { await change() } }
                            .buttonStyle(SoftButtonStyle(prominent: true)).disabled(!canSubmit)
                            .help(t("Menja PIN na kartici. Tačan trenutni PIN vraća brojač pokušaja na 3."))
                        if working { ProgressView().controlSize(.small) }
                    }
                    Text(t("Posle 3 pogrešna unosa trenutnog PIN-a kartica se zaključava. Proverite PIN pre slanja."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let (m, ok) = message {
                    Label(t(m), systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .red).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task(id: cardPresent) { await loadTries() }
    }

    private func pinField(_ title: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t(title)).font(.callout).foregroundStyle(.secondary)
            SecureField(t(""), text: value).textFieldStyle(.roundedBorder).font(.title3.monospacedDigit())
                .onChangeOf(value.wrappedValue) { _, v in
                    let digits = String(v.filter(\.isNumber).prefix(8))
                    if digits != v { value.wrappedValue = digits }
                }
        }
    }

    private func loadTries() async {
        guard cardPresent, monitor.state != .reading(.detect) else { return }
        tries = try? await monitor.withCard { try await $0.pinTriesLeft() }
    }

    private func change() async {
        working = true
        defer { working = false }
        do {
            try await monitor.withCard { try await $0.changePIN(old: old, new: new) }
            message = ("PIN je promenjen. Od sada koristite novi PIN.", true)
            old = ""; new = ""; repeatNew = ""
        } catch {
            message = (error.localizedDescription, false)
        }
        await loadTries()
    }
}

/// Type-erased label style, to switch between icon-only and full labels.
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

extension Color {
    /// Blue from the app icon. Primary buttons use it instead of the system accent,
    /// so "Štampaj" never turns red on Macs with a red accent color.
    static let brand = Color(red: 0.16, green: 0.43, blue: 0.93)
}

// MARK: - Sidebar rows

/// One sidebar item: full-width click target, soft hover, selected state like a native sidebar.
struct SidebarRow<Content: View>: View {
    let route: Route
    @Binding var selection: Route?
    /// Small lock at the end: the trial or package no longer covers this screen.
    var locked = false
    @ViewBuilder let content: Content
    @State private var hover = false

    var body: some View {
        let selected = selection == route
        Button { selection = route } label: {
            HStack(spacing: 4) {
                content.labelStyle(SidebarLabelStyle())
                if locked {
                    Spacer(minLength: 0)
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary)
                }
            }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(selected ? 0.11 : hover ? 0.06 : 0)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.3), value: hover)
    }
}

/// Icons in a fixed-width column, so every title starts at the same place.
struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.frame(width: 20, alignment: .center)
            configuration.title
        }
    }
}

// MARK: - Sidebar hover

/// Soft highlight behind a sidebar row while the pointer is over it (0.3 s ease).
struct HoverRow: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.primary.opacity(hover ? 0.07 : 0))
                    .padding(.horizontal, -8).padding(.vertical, -4)
            )
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.3), value: hover)
    }
}

extension View {
    func hoverRow() -> some View { modifier(HoverRow()) }
}

// MARK: - Electronic signature (state cloud signature)

/// Guides the user to the free qualified cloud signature of the eID portal. Login there
/// works with the ID card through this app, or with the ConsentID mobile app.
struct SignatureView: View {
    @EnvironmentObject var monitor: CardMonitor
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Potpis u oblaku")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Država besplatno daje kvalifikovani elektronski potpis u oblaku. Njime potpisujete dokumente bez dodatnog čitača ili kartice, a potpis ima istu pravnu snagu kao svojeručni."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 10) {
                    Button { NSWorkspace.shared.open(URL(string: "https://cloud.eid.gov.rs/")!) } label: {
                        Label(t("Otvori potpis u oblaku"), systemImage: "signature")
                    }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                    .help(t("Otvara državni portal za potpis u oblaku."))
                    Button(t("Saznajte više")) { NSWorkspace.shared.open(URL(string: "https://cloud.eid.gov.rs/ca")!) }
                        .buttonStyle(SoftButtonStyle())
                }

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "square.and.pencil").foregroundStyle(Color.brand)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(t("PDF možete da potpišete i ličnom kartom, direktno u ovoj aplikaciji, bez portala."))
                            .fixedSize(horizontal: false, vertical: true)
                        Button(t("Potpiši PDF ličnom kartom")) { monitor.route = .sign }.buttonStyle(SoftButtonStyle()).controlSize(.small)
                            .help(t("Otvara ekran za potpis dokumenata ličnom kartom."))
                    }
                }
                .font(.callout).padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.brand.opacity(0.07)))

                steps("Prvi put (jednom)", [
                    "Napravite nalog na eid.gov.rs, ako ga nemate. Prijava ide ličnom kartom, preko ove aplikacije.",
                    "Na eid.gov.rs sami generišite parametre za aplikaciju ConsentID (sa ličnom kartom ne morate na šalter) i unesite ih u aplikaciju na telefonu.",
                    "Na portalu izdajte kvalifikovani elektronski sertifikat u oblaku. Besplatan je.",
                ])
                steps("Potpisivanje", [
                    "Kliknite „Otvori potpis u oblaku“ i prijavite se ličnom kartom ili aplikacijom ConsentID.",
                    "Izaberite dokument i potpišite ga po uputstvu na portalu.",
                    "Sačuvajte potpisan dokument i pošaljite ga kome treba.",
                ])

                Label(t("Potpis u oblaku radi bez obzira na to koju ličnu kartu imate, i kada na kartici postoji samo sertifikat za prijavu."),
                      systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                SignatureGuide()
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func steps(_ title: String, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(title)).font(.headline)
            ForEach(Array(items.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(t("\(i + 1)")).font(.callout.weight(.semibold).monospacedDigit())
                        .frame(width: 22, height: 22).background(Circle().fill(.quaternary))
                    Text(t(s)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - "Šta mi treba?" guide

/// Answers to the situations people most often get stuck in (eID FAQ and user forums, 2024-2026).
/// Facts follow eid.gov.rs: with a certificate on the ID card, ConsentID parameters are issued
/// online on the eID portal, without a visit to a counter.
struct SignatureGuide: View {
    struct Item: Identifiable {
        let title: String
        let icon: String
        let steps: [String]
        var link: (String, String)? = nil
        var id: String { title }
    }

    static let items: [Item] = [
        Item(title: "Želim da potpisujem telefonom, bez čitača", icon: "iphone", steps: [
            "Prijavite se na eid.gov.rs ličnom kartom, preko ove aplikacije. Ako nemate nalog, napravite ga istom prijavom.",
            "Na portalu sami generišite parametre za aplikaciju ConsentID. Sa sertifikatom na ličnoj karti ne morate na šalter.",
            "Na telefon instalirajte ConsentID i unesite parametre.",
            "Na portalu izdajte kvalifikovani sertifikat u klaudu. Besplatan je i važi 5 godina.",
        ], link: ("Otvori eid.gov.rs", "https://eid.gov.rs")),
        Item(title: "Promenio sam telefon ili sam ga resetovao", icon: "arrow.triangle.2.circlepath", steps: [
            "Ako imate stari telefon, prenesite ID iz aplikacije ConsentID na novi po uputstvu za bekap, bez odlaska na šalter.",
            "Ako starog telefona nema ili bekap ne prolazi: prijavite se na eid.gov.rs ličnom kartom i sami generišite nove parametre.",
            "Obrišite ConsentID sa telefona, instalirajte ga ponovo i unesite nove parametre.",
        ], link: ("Česta pitanja na eid.gov.rs", "https://eid.gov.rs/sr-Latn-RS/najcesca-pitanja-i-odgovori")),
        Item(title: "ConsentID javlja grešku ili traži nove parametre", icon: "exclamationmark.bubble", steps: [
            "Prijavite se na eid.gov.rs ličnom kartom i generišite nove parametre.",
            "Obrišite aplikaciju ConsentID, instalirajte je ponovo i unesite nove parametre.",
            "Ako se i dalje ne aktivira, pišite podršci preko kontakt forme na eUpravi.",
        ], link: ("Česta pitanja na eid.gov.rs", "https://eid.gov.rs/sr-Latn-RS/najcesca-pitanja-i-odgovori")),
        Item(title: "Dugme za potpis ne reaguje ili potpisivanje ne uspe", icon: "hand.tap", steps: [
            "Odjavite se i prijavite istim načinom kojim potpisujete: ličnom kartom za potpis karticom, aplikacijom ConsentID za potpis u oblaku.",
            "Proverite u ovoj aplikaciji da sertifikat na kartici važi i da PIN nije zaključan (ekran lične karte, deo „Prijava na eUpravu“).",
            "Probajte drugi pregledač: Safari, Chrome, Brave ili Firefox.",
        ]),
        Item(title: "Sertifikat na ličnoj karti je istekao", icon: "calendar.badge.exclamationmark", steps: [
            "Nov sertifikat se upisuje na karticu u policijskoj upravi, na šalteru za lične karte. Od kuće ne može da se obnovi.",
            "Do tada možete da potpisujete u oblaku, ako ste ga ranije aktivirali.",
            "Posle upisa, u ovoj aplikaciji uključite „Podseti me pre isteka“, da vas sledeći put macOS podseti na vreme.",
        ]),
        Item(title: "PIN je zaključan posle 3 pogrešna unosa", icon: "lock", steps: [
            "Zaključan PIN se otključava samo u policijskoj upravi, uz zahtev za deblokadu.",
            "Dok ne ostanete bez pokušaja, broj preostalih vidite u ovoj aplikaciji na ekranu lične karte.",
        ]),
        Item(title: "Nemam čitač ili kartica nema sertifikat", icon: "person.text.rectangle", steps: [
            "Parametre za ConsentID preuzmite na šalteru pošte, opštine, lokalne poreske administracije ili Mobi banke.",
            "Ponesite ličnu kartu. Posle toga sve ostalo radite od kuće, telefonom.",
        ], link: ("Spisak šaltera", "https://euprava.gov.rs/eidlokacije")),
    ]

    @State private var open: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t("Šta mi treba?")).font(.headline)
            Text(t("Izaberite šta vam se dešava.")).font(.callout).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(Array(Self.items.enumerated()), id: \.element.id) { i, item in
                    if i > 0 { Divider().padding(.leading, 40) }
                    row(item)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(.panelFill))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
        }
    }

    private func row(_ item: Item) -> some View {
        let isOpen = open == item.id
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.3)) { open = isOpen ? nil : item.id }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.icon).frame(width: 18).foregroundStyle(Color.brand)
                    Text(t(item.title)).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(item.steps.enumerated()), id: \.offset) { n, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(t("\(n + 1).")).font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 18, alignment: .trailing)
                            Text(t(step)).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let (label, url) = item.link {
                        Button(t(label)) { NSWorkspace.shared.open(URL(string: url)!) }
                            .buttonStyle(SoftButtonStyle()).controlSize(.small).padding(.top, 2)
                    }
                }
                .padding(.leading, 30)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
    }
}

// MARK: - Read list, large

/// Every card read today in one table: search, open, remove, export. Opened from "Očitano" in the sidebar.
struct HistoryView: View {
    @EnvironmentObject var monitor: CardMonitor
    @State private var query = ""
    @State private var selection = Set<CardDocument.ID>()
    @State private var confirmClear = false

    private var shown: [CardDocument] { monitor.history.filter { $0.matches(query) } }

    /// 1 kartica, 2-4 kartice, 5 kartica (21 kartica, 22 kartice, 12 kartica).
    nonisolated static func cards(_ n: Int) -> String {
        let d = n % 10, h = n % 100
        return (2...4).contains(d) && !(12...14).contains(h) ? "kartice" : "kartica"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("Očitano danas")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t(monitor.history.isEmpty ? "Još nijedna kartica nije očitana."
                           : "\(monitor.history.count) " + Self.cards(monitor.history.count) + ". Dvoklik otvara karticu. Lista se briše na kraju dana."))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { Output.save(CSV.make(shown), name: "ocitani-dokumenti", type: "csv") } label: {
                    Label(t("Izvezi u Excel"), systemImage: "tablecells")
                }
                .buttonStyle(SoftButtonStyle()).fixedSize()
                .disabled(shown.isEmpty || !License.shared.allows(.export))
                .help(t("Čuva prikazane kartice kao CSV fajl za Excel."))
                Button(role: .destructive) { confirmClear = true } label: { Label(t("Isprazni listu…"), systemImage: "trash") }
                    .buttonStyle(SoftButtonStyle()).fixedSize()
                    .disabled(monitor.history.isEmpty)
            }
            TextField(t("Pretraga po imenu, JMBG-u, tablicama…"), text: $query)
                .textFieldStyle(.roundedBorder)
            Table(shown, selection: $selection) {
                TableColumn(t("Vreme")) { d in Text(d.readAt.formatted(date: .omitted, time: .shortened)).monospacedDigit() }
                    .width(60)
                TableColumn(t("Ime i prezime")) { d in
                    Label { Text(t(d.shownName)).lineLimit(1) } icon: { Image(systemName: d.kind.symbol).foregroundStyle(.secondary) }
                }
                TableColumn(t("Dokument")) { d in Text(t(d.kind.rawValue)).foregroundStyle(.secondary).lineLimit(1) }
                    .width(min: 120, ideal: 170)
                TableColumn(t("Važi do")) { d in Text(d.expiry.isEmpty ? "" : d.expiry).monospacedDigit().foregroundStyle(.secondary) }
                    .width(90)
            }
            .contextMenu(forSelectionType: CardDocument.ID.self) { ids in
                if let id = ids.first, ids.count == 1 { Button(t("Otvori")) { monitor.route = .doc(id) } }
                Button(t("Ukloni sa liste"), role: .destructive) {
                    for d in monitor.history where ids.contains(d.id) { monitor.remove(d) }
                }
            } primaryAction: { ids in
                if let id = ids.first { monitor.route = .doc(id) }
            }
        }
        .padding(28)
        .confirmationDialog(t("Isprazniti listu očitanih?"), isPresented: $confirmClear) {
            Button(t("Isprazni listu"), role: .destructive) { monitor.clearHistory() }
        } message: {
            Text(t("Svi očitani dokumenti se brišu sa liste i iz ovog Mac-a. Ovo ne može da se vrati."))
        }
    }
}
