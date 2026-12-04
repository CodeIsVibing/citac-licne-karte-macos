import SwiftUI

/// "Prijava gosta": the guest's ID card data in the order the eTurista form asks for it.
/// eTurista has no file import for hosts, so the help is copying: click a value, paste it into
/// the form, the next value is highlighted. The floating window stays above the browser and
/// never takes focus, so the cursor stays in the browser form field.
enum GuestData {
    static let portal = URL(string: "https://www.portal.eturista.gov.rs/")!

    struct Item: Identifiable, Hashable {
        let label: String
        let value: String
        var hint: String? = nil
        var id: String { label }
    }

    static func items(_ d: CardDocument) -> [Item] {
        let date = { (s: String) in s.hasSuffix(".") ? String(s.dropLast()) : s }
        let sex: String = {
            switch d.value("Pol").uppercased().prefix(1) {
            case "M", "М": return "Muški"
            case "Ž", "Ж", "F", "Z": return "Ženski"
            default: return d.value("Pol")
            }
        }()
        let address = d.value("Prebivalište", "Prebivalište i adresa stana")
        let parts = address.components(separatedBy: ", ")
        var list: [Item] = [
            Item(label: "Ime", value: d.givenName),
            Item(label: "Prezime", value: d.surname),
            Item(label: "Datum rođenja", value: date(d.value("Datum rođenja"))),
            Item(label: "Pol", value: sex, hint: "izbor u listi"),
        ]
        if d.kind == .id {
            list += [
                Item(label: "JMBG", value: d.personalNumber),
                Item(label: "Država prebivališta", value: "Srbija", hint: "izbor u listi"),
                Item(label: "Mesto prebivališta", value: parts.first ?? ""),
                Item(label: "Adresa", value: parts.count > 1 ? parts.last! : ""),
            ]
        } else {
            list += [
                Item(label: "Državljanstvo", value: d.value("Državljanstvo"), hint: "izbor u listi"),
                Item(label: "Evidencijski broj stranca", value: d.personalNumber),
                Item(label: "Broj dokumenta", value: d.value("Broj dokumenta")),
                Item(label: "Adresa u Srbiji", value: address),
            ]
        }
        return list.filter { !$0.value.isEmpty }
    }
}

/// Which values were copied, shared by the screen and the floating window. Resets for each new card.
@MainActor
final class GuestCopyState: ObservableObject {
    static let shared = GuestCopyState()
    @Published var copied: Set<String> = []
    @Published var docID: UUID?

    func sync(_ id: UUID?) { if id != docID { docID = id; copied = [] } }

    func copy(_ item: GuestData.Item) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t(item.value), forType: .string)
        copied.insert(item.id)
    }
}

/// The value list, used on the screen and in the floating window.
struct GuestFieldList: View {
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var state = GuestCopyState.shared
    var compact = false

    private var guest: CardDocument? {
        guard let d = monitor.current, d.kind != .medical, d.kind != .vehicle else { return nil }
        return d
    }

    var body: some View {
        Group {
            if let g = guest {
                let items = GuestData.items(g)
                let next = items.first { !state.copied.contains($0.id) }?.id
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element) { i, item in
                        if i > 0 { Divider().padding(.leading, compact ? 10 : 46) }
                        row(item, number: i + 1, isNext: item.id == next)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(.panelFill))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
                .onAppear { state.sync(g.id) }
                .onChangeOf(g.id) { _, id in state.sync(id) }
            } else {
                Label(t("Ubacite ličnu kartu gosta u čitač."), systemImage: "creditcard")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(compact ? 12 : 16)
            }
        }
    }

    private func row(_ item: GuestData.Item, number: Int, isNext: Bool) -> some View {
        let done = state.copied.contains(item.id)
        return Button { state.copy(item) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !compact {
                    Text(t("\(number)")).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 22, height: 22).background(Circle().fill(.quaternary.opacity(0.6)))
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(item.label) + (item.hint.map { " · " + t($0) } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(t(item.value)).font(compact ? .callout.weight(.medium) : .body.weight(.medium))
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                Image(systemName: done ? "checkmark.circle.fill" : "doc.on.doc")
                    .foregroundStyle(done ? Color.green : isNext ? Color.brand : Color.secondary.opacity(0.6))
                    .replaceTransition()
            }
            .padding(.horizontal, compact ? 10 : 12).padding(.vertical, compact ? 7 : 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 7).fill(isNext ? Color.brand.opacity(0.09) : .clear).padding(2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: isNext)
        .help(t("Kopiraj: \(item.value)"))
    }
}

struct GuestView: View {
    @EnvironmentObject var monitor: CardMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Prijava gosta")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Podaci sa lične karte gosta, redom kojim ih traži forma eTurista. Kliknite podatak da ga kopirate, pa ga nalepite u formu (⌘V). Sledeći podatak je označen."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Button { GuestPanel.show(monitor: monitor) } label: { Label(t("Plutajući prozor"), systemImage: "macwindow.on.rectangle") }
                        .buttonStyle(SoftButtonStyle(prominent: true))
                        .help(t("Mali prozor sa podacima koji ostaje iznad pregledača"))
                    Link(destination: GuestData.portal) { Label(t("Otvori eTurista"), systemImage: "safari") }
                        .buttonStyle(SoftButtonStyle())
                }
                if case .reading(let step) = monitor.state {
                    ReadingProgress(step: step).padding(-40).padding(.vertical, 8)
                } else if case .failed(let msg) = monitor.state {
                    HStack(spacing: 10) {
                        Label(t("Čitanje nije uspelo: \(msg)"), systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(t("Pokušaj ponovo")) { monitor.readNow() }.buttonStyle(SoftButtonStyle())
                    }
                } else {
                    if let g = monitor.current, g.kind != .medical, g.kind != .vehicle {
                        HStack(spacing: 12) {
                            if let p = g.photo, let img = NSImage(data: p) {
                                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                    .frame(width: 42, height: 56).clipShape(RoundedRectangle(cornerRadius: 5))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("GOST")).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                                Text(t(g.fullName)).font(.title3.weight(.semibold))
                            }
                        }
                    }
                    GuestFieldList()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Label(t("Uz plutajući prozor: kliknite polje u formi, pa podatak u prozoru, pa ⌘V. Pregledač ostaje aktivan, ne morate da prelazite iz programa u program."),
                          systemImage: "lightbulb").fixedSize(horizontal: false, vertical: true)
                    Label(t("Gost se prijavljuje odmah po dolasku. Pri ručnom unosu vreme dolaska može biti najviše 2 sata unazad."),
                          systemImage: "clock").fixedSize(horizontal: false, vertical: true)
                    Label(t("Podaci ne izlaze sa ovog Mac-a. Lista očitanih se briše na kraju dana."),
                          systemImage: "lock").fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
}

/// Always-on-top window that never activates the app: clicks copy a value while the browser keeps focus.
@MainActor
enum GuestPanel {
    private static var panel: NSPanel?
    static var isVisible: Bool { panel?.isVisible == true }

    final class FirstClickHost<V: View>: NSHostingView<V> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    static func show(monitor: CardMonitor) {
        if let panel { panel.orderFrontRegardless(); return }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 290, height: 430),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.title = t("Gost za eTurista")
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = FirstClickHost(rootView: ScrollView { GuestFieldList(compact: true).padding(10) }
            .environmentObject(monitor))
        if let screen = NSScreen.main?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 310, y: screen.maxY - 20))
        }
        p.orderFrontRegardless()
        panel = p
    }
}
