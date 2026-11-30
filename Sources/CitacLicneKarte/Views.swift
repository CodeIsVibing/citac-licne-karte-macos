import SwiftUI

enum Route: Hashable {
    case live, firefox, pin
    case doc(UUID)
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var monitor: CardMonitor
    @EnvironmentObject var updater: Updater
    @State private var firefox = FirefoxStatus.check()
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $monitor.route) {
                Section {
                    Label { Text("Čitač") } icon: { StatusDot(color: monitor.state.color) }
                        .tag(Route.live)
                }
                if !monitor.history.isEmpty {
                    Section("Očitano (\(monitor.history.count))") {
                        ForEach(monitor.history) { d in
                            Label {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(d.fullName).lineLimit(1)
                                    Text(d.kind.rawValue).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: d.kind.symbol) }
                            .tag(Route.doc(d.id))
                        }
                    }
                }
                Section("Alati") {
                    Label("Prijava na eUpravu", systemImage: firefox.ready ? "checkmark.seal" : "exclamationmark.triangle")
                        .tag(Route.firefox)
                    Label("Promena PIN-a", systemImage: "key").tag(Route.pin)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    UpdateFooter().padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            Group {
                switch monitor.route ?? .live {
                case .live: LiveView()
                case .firefox: FirefoxView(status: $firefox)
                case .pin: PinView()
                case .doc(let id):
                    if let d = monitor.history.first(where: { $0.id == id }) { DocumentView(doc: d, fromHistory: true) }
                    else { LiveView() }
                }
            }
            .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            await updater.checkIfStale()
            // --auto-update: runs the same update as the Ažuriraj button (used to test updates)
            if CommandLine.arguments.contains("--auto-update"), case .available = updater.state {
                await updater.update()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            firefox = FirefoxStatus.check()
            Task { await updater.checkIfStale() }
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
        .help("Verzija \(Repo.version)")
    }

    @ViewBuilder private var status: some View {
        switch updater.state {
        case .idle:
            Text("Verzija \(Repo.version)").foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Proveravam na GitHub-u…") }.foregroundStyle(.secondary)
        case .upToDate:
            Label("Najnovija verzija (\(Repo.version))", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .available(let v, _):
            Label("Nova verzija \(v)", systemImage: "arrow.down.circle.fill").fontWeight(.semibold).foregroundStyle(.blue)
        case .updating:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Instaliram novu verziju…") }
        case .failed(let msg):
            Label("Provera nije uspela", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(msg)
        }
    }

    @ViewBuilder private var actions: some View {
        switch updater.state {
        case .available(let v, let notes):
            HStack(spacing: 8) {
                Button("Ažuriraj") { Task { await updater.update() } }.buttonStyle(.borderedProminent)
                if !notes.isEmpty {
                    Button("Šta je novo") { showNotes = true }.buttonStyle(.link)
                        .popover(isPresented: $showNotes, arrowEdge: .trailing) { ReleaseNotes(version: v, notes: notes) }
                }
            }
        case .updating, .checking:
            Button("Proveri ažuriranja") {}.buttonStyle(.bordered).disabled(true)
        default:
            Button { Task { await updater.check(manual: true) } } label: {
                Label("Proveri ažuriranja", systemImage: "arrow.triangle.2.circlepath")
            }.buttonStyle(.bordered)
        }
    }
}

struct ReleaseNotes: View {
    let version: String
    let notes: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Šta je novo u verziji \(version)").font(.headline)
            ScrollView {
                Text((try? AttributedString(markdown: notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(notes))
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
                       text: "Čitač ide u USB priključak. macOS ga prepoznaje sam, poseban drajver nije potreban.")
            case .waitingForCard:
                Prompt(symbol: "creditcard", tint: .orange, pulse: true,
                       title: "Ubacite karticu u čitač",
                       text: "Lična karta, zdravstvena knjižica ili saobraćajna dozvola, čipom prema čitaču. Čitanje počinje samo.",
                       footnote: "Čitač: \(monitor.readerName)")
            case .reading(let step):
                ReadingProgress(step: step)
            case .unreadableCard:
                Prompt(symbol: "exclamationmark.triangle", tint: .orange,
                       title: "Kartica ne odgovara",
                       text: "Izvadite karticu, proverite da je okrenuta čipom prema čitaču i ubacite je ponovo.")
            case .failed(let msg):
                Prompt(symbol: "xmark.octagon", tint: .red, title: "Čitanje nije uspelo", text: msg,
                       action: ("Pokušaj ponovo", { monitor.readNow() }))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: monitor.state)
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

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(tint)
                .symbolEffect(.pulse, options: .repeating, isActive: pulse)
                .frame(width: 104, height: 104)
                .background(Circle().fill(tint.opacity(0.1)))
                .padding(.bottom, 6)
            Text(title).font(.title2.weight(.semibold))
            Text(text).font(.body).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            if let action {
                Button(action.0, action: action.1).buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            }
            if let footnote { Text(footnote).font(.caption).foregroundStyle(.tertiary).padding(.top, 10) }
        }
        .padding(40)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

struct ReadingProgress: View {
    let step: ReadStep
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Čitam karticu").font(.title2.weight(.semibold))
            Text("Ne vadite karticu dok čitanje traje.").foregroundStyle(.secondary).padding(.bottom, 6)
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
                    Text(s.title).foregroundStyle(s.rawValue > step.rawValue ? .secondary : .primary)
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
    @AppStorage("cyrillicPrint") private var cyrillic = true
    @State private var copied: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                actions
                if doc.kind == .medical { medicalNote }
                ForEach(doc.groups, id: \.self) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(g.title).font(.headline)
                        VStack(spacing: 0) {
                            ForEach(Array(g.fields.enumerated()), id: \.element) { i, f in
                                if i > 0 { Divider().padding(.leading, 12) }
                                FieldRow(field: f, copied: $copied)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
                    }
                }
                Text("Kliknite na podatak da ga kopirate.").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .transition(.opacity)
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
                Text(doc.kind.rawValue.uppercased()).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Text(doc.fullName).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    .textSelection(.enabled)
                if !doc.personalNumber.isEmpty {
                    Text(doc.personalNumber).font(.body.monospacedDigit()).foregroundStyle(.secondary).textSelection(.enabled)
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
            Button { Output.print(doc, cyrillic: cyrillic) } label: { Label("Štampaj", systemImage: "printer") }
                .buttonStyle(.borderedProminent).keyboardShortcut("p").fixedSize()
            Button { Output.save(Output.pdf(doc, cyrillic: cyrillic), name: doc.fileName, type: "pdf") } label: {
                Label("Sačuvaj PDF", systemImage: "arrow.down.doc")
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .keyboardShortcut("s").fixedSize().help("Sačuvaj PDF")
            Button {
                let text = doc.groups.flatMap(\.fields).map { "\($0.label): \($0.value)" }.joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = "__all"
            } label: {
                Label(copied == "__all" ? "Kopirano" : "Kopiraj sve", systemImage: copied == "__all" ? "checkmark" : "doc.on.doc")
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .fixedSize().help("Kopiraj sve podatke")
            Spacer(minLength: compact ? 8 : 16)
            if !compact { Text("Štampa:").foregroundStyle(.secondary).fixedSize() }
            Picker("Štampa", selection: $cyrillic) {
                Text(compact ? "Ćir" : "Ćirilica").tag(true)
                Text(compact ? "Lat" : "Latinica").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Pismo naziva polja na štampi i u PDF-u")
            if fromHistory {
                Button(role: .destructive) { monitor.remove(doc); monitor.route = .live } label: { Image(systemName: "trash") }
                    .fixedSize().help("Ukloni sa liste")
            }
        }
    }

    private var medicalNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle").foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 6) {
                Text("Datum overe na kartici se ne menja kada se knjižica overi. Tačan datum je na RFZO portalu.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Proveri overu na rfzo.rs") {
                    NSWorkspace.shared.open(URL(string: "https://rfzo.rs/proveraUplateDoprinosa2.php")!)
                }.buttonStyle(.link)
            }
        }
        .font(.callout)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.blue.opacity(0.08)))
    }
}

struct FieldRow: View {
    let field: Field
    @Binding var copied: String?
    @State private var hover = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(field.value, forType: .string)
            copied = field.label
            Task { try? await Task.sleep(for: .seconds(1.4)); if copied == field.label { copied = nil } }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(field.label).foregroundStyle(.secondary).frame(width: 190, alignment: .leading)
                Text(field.value).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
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
        .help("Kopiraj")
    }
}

struct ValidityChip: View {
    let doc: CardDocument
    var body: some View {
        let (text, color): (String, Color) = {
            guard let days = doc.daysLeft else { return ("Važi do: \(doc.expiry)", .secondary) }
            if days < 0 { return ("Istekla \(doc.expiry)", .red) }
            if days <= 60 { return ("Ističe za \(days) \(days == 1 ? "dan" : "dana") (\(doc.expiry))", .orange) }
            return ("Važi do \(doc.expiry)", .green)
        }()
        Label(text, systemImage: color == .green ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .font(.callout.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}

// MARK: - Firefox / eUprava

struct FirefoxView: View {
    @Binding var status: FirefoxStatus
    @State private var working = false
    @State private var message: (String, Bool)?
    @State private var autoSelect = CertificateAutoSelect.isEnabled
    @State private var autoSelectError: String?

    private let portals = [
        ("eUprava", "Portal elektronske uprave", "https://euprava.gov.rs"),
        ("eFaktura (SEF)", "Sistem elektronskih faktura", "https://efaktura.mfin.gov.rs/login"),
        ("eID", "Portal za elektronsku identifikaciju", "https://eid.gov.rs"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Prijava ličnom kartom").font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text("Lična karta radi u Firefox-u preko modula, a u Safari-ju, Chrome-u i Brave-u preko sistemskog drajvera iz ove aplikacije. Kada portal zatraži PIN, macOS prikazuje svoj prozor za unos.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    CheckRow(ok: status.firefox, title: "Firefox je instaliran")
                    Divider().padding(.leading, 40)
                    CheckRow(ok: status.module, title: "Modul za ličnu kartu je instaliran")
                    Divider().padding(.leading, 40)
                    CheckRow(ok: status.policy, title: "Firefox koristi ličnu kartu")
                    Divider().padding(.leading, 40)
                    CheckRow(ok: status.systemDriver, title: "Safari, Chrome i Brave (sistemski drajver, novo)")
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))

                if !status.ready || working {
                    HStack(spacing: 12) {
                        Button { Task { await setup() } } label: {
                            Text(working ? "Podešavam…" : "Podesi automatski")
                        }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(working)
                        if working { ProgressView().controlSize(.small) }
                    }
                    Text(working ? "Ako Firefox nije instaliran, preuzimanje traje minut ili dva."
                                 : "macOS će tražiti lozinku ovog Mac-a, jer se podešavanje upisuje za sve korisnike.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let (m, ok) = message {
                    Label(m, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .orange).fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Bez izbora sertifikata").font(.headline)
                    Toggle(isOn: Binding(get: { autoSelect }, set: { on in
                        autoSelectError = nil
                        if on {
                            do { try CertificateAutoSelect.enable(); autoSelect = true }
                            catch { autoSelectError = error.localizedDescription }
                        } else {
                            CertificateAutoSelect.disable(); autoSelect = false
                        }
                    })) {
                        Text("Na eid.gov.rs odmah koristi sertifikat sa lične karte, bez prozora za izbor")
                    }
                    .toggleStyle(.switch)
                    Text("Važi za Safari, Brave, Chrome i Edge. Pri uključivanju lična karta mora biti u čitaču. Posle toga zatvorite pregledač (Cmd + Q) i otvorite ga ponovo; on onda traži samo PIN.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let e = autoSelectError {
                        Label(e, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if status.ready {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Otvori u Firefox-u").font(.headline)
                        HStack(spacing: 12) {
                            ForEach(portals, id: \.0) { p in
                                Button { FirefoxSetup.open(p.2) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(p.0).font(.body.weight(.semibold))
                                        Text(p.1).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Kako se prijavljujete").font(.headline)
                        ForEach(Array([
                            "Ubacite ličnu kartu u čitač.",
                            "Na portalu izaberite prijavu kvalifikovanim elektronskim sertifikatom.",
                            "Firefox nudi sertifikate. Izaberite sertifikat za autentifikaciju.",
                            "Unesite PIN lične karte.",
                        ].enumerated()), id: \.offset) { i, s in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1)").font(.callout.weight(.semibold).monospacedDigit())
                                    .frame(width: 22, height: 22).background(Circle().fill(.quaternary))
                                Text(s).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func setup() async {
        working = true
        message = nil
        let r = await FirefoxSetup.run()
        working = false
        status = FirefoxStatus.check()
        switch r {
        case .success:
            message = status.ready ? ("Sve je spremno. Ako je Firefox bio otvoren, zatvorite ga (Cmd + Q) i otvorite ponovo.", true)
                                   : ("Podešavanje je završeno, ali provera i dalje ne prolazi. Pokušajte ponovo.", false)
        case .failure(let e):
            message = (e.localizedDescription, false)
        }
    }
}

struct CheckRow: View {
    let ok: Bool
    let title: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3).foregroundStyle(ok ? .green : .secondary).frame(width: 20)
            Text(title)
            Spacer()
            Text(ok ? "Spremno" : "Nije podešeno").font(.callout).foregroundStyle(ok ? Color.secondary : Color.orange)
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
                    Text("Promena PIN-a").font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text("PIN lične karte se koristi za prijavu na eUpravu i eFakturu. Važi za karte izdate od 2014.")
                        .foregroundStyle(.secondary)
                }
                if !cardPresent {
                    Label("Ubacite ličnu kartu u čitač.", systemImage: "creditcard").foregroundStyle(.orange)
                } else {
                    if let tries {
                        Label(tries == 0 ? "PIN je zaključan." : "Preostalo pokušaja: \(tries) od 3",
                              systemImage: tries == 3 ? "lock.open" : "exclamationmark.lock")
                            .foregroundStyle(tries == 3 ? Color.secondary : tries == 0 ? Color.red : Color.orange)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        pinField("Trenutni PIN", $old)
                        pinField("Novi PIN", $new)
                        pinField("Ponovite novi PIN", $repeatNew)
                        if let e = newError { Text(e).font(.callout).foregroundStyle(.orange) }
                    }
                    .frame(maxWidth: 320)
                    HStack(spacing: 12) {
                        Button("Promeni PIN") { Task { await change() } }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(!canSubmit)
                        if working { ProgressView().controlSize(.small) }
                    }
                    Text("Posle 3 pogrešna unosa trenutnog PIN-a kartica se zaključava. Proverite PIN pre slanja.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let (m, ok) = message {
                    Label(m, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(ok ? .green : .red).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .task(id: cardPresent) { await loadTries() }
    }

    private func pinField(_ title: String, _ value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            SecureField("", text: value).textFieldStyle(.roundedBorder).font(.title3.monospacedDigit())
                .onChange(of: value.wrappedValue) { _, v in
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
