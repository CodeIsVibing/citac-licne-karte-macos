import SwiftUI
import UniformTypeIdentifiers

/// "Provera potpisa": drop a signed PDF, see who signed it, when, and whether it changed since.
/// Preview shows nothing about signatures and Adobe often says "UNKNOWN" for Serbian issuers.
struct VerifyView: View {
    @State private var file: URL?
    @State private var results: [PDFSignature]?
    @State private var working = false
    @State private var dropHover = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Provera potpisa")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Proverite ko je potpisao PDF, kada, i da li je dokument menjan posle potpisa. Prepoznaje potpise ličnom kartom (MUP), potpis u oblaku (eID) i sertifikate Pošte."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                dropZone
                if working {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t("Proveravam potpis…")).foregroundStyle(.secondary) }
                }
                if let results, let file, !working { report(results, file) }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear {
            if let i = CommandLine.arguments.firstIndex(of: "--verify-file"), i + 1 < CommandLine.arguments.count, file == nil {
                Task { await check(URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
            }
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.badge.ellipsis").font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
            Text(t(file == nil ? "Prevucite potpisan PDF ovde" : "Prevucite drugi PDF ovde")).font(.headline)
            Button { choose() } label: { Label(t("Izaberi PDF…"), systemImage: "folder") }
                .buttonStyle(SoftButtonStyle(prominent: file == nil))
                .help(t("Izaberite potpisan PDF. Možete i da ga prevučete ovde."))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
        .background(RoundedRectangle(cornerRadius: 12).fill(dropHover ? Color.brand.opacity(0.08) : Color.primary.opacity(0.02)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(dropHover ? Color.brand : Color.secondary.opacity(0.35),
                                                                 style: StrokeStyle(lineWidth: 1.2, dash: [6, 4])))
        .animation(.easeOut(duration: 0.3), value: dropHover)
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return false }
            Task { await check(u) }
            return true
        } isTargeted: { dropHover = $0 }
    }

    @ViewBuilder private func report(_ sigs: [PDFSignature], _ file: URL) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(t(file.lastPathComponent), systemImage: "doc.richtext").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            if sigs.isEmpty {
                verdict(icon: "minus.circle", color: .secondary, title: "U ovom PDF-u nema elektronskog potpisa",
                        text: "Skeniran ili nacrtan potpis na papiru nije elektronski potpis. Dokument potpisan elektronski nosi potpis u samom fajlu.")
            }
            if sigs.count > 1 { summary(sigs) }
            ForEach(Array(sigs.enumerated()), id: \.element.id) { i, s in card(s, number: sigs.count > 1 ? i + 1 : nil) }
            if !sigs.isEmpty {
                Text(t("Opoziv sertifikata se proverava preko interneta kada je veza dostupna.")).font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    /// Several signatures: how many, and which one covers the document as it is now.
    private func summary(_ sigs: [PDFSignature]) -> some View {
        let current = sigs.lastIndex { $0.coverage == .wholeDocument }
        let changed = sigs.last?.changedAt ?? sigs.compactMap(\.changedAt).max()
        return Label {
            Text(t(current.map { "Potpisa u dokumentu: \(sigs.count). Trenutnu verziju dokumenta pokriva potpis broj \($0 + 1) (\(sigs[$0].signer)); raniji potpisi su dati na ranije verzije." }
                   ?? "Potpisa u dokumentu: \(sigs.count). Nijedan ne pokriva trenutnu verziju: dokument je dopunjen posle poslednjeg potpisa\(changed.map { " (" + Self.time($0) + ")" } ?? "")."))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: current == nil ? "exclamationmark.triangle.fill" : "list.number").foregroundStyle(current == nil ? .orange : .secondary)
        }
        .font(.callout)
    }

    private func card(_ s: PDFSignature, number: Int?) -> some View {
        let v = Self.verdict(s)
        let covers = s.coverage == .wholeDocument
        return VStack(alignment: .leading, spacing: 0) {
            verdict(icon: v.icon, color: v.color, title: (number.map { "\($0). " } ?? "") + v.title, text: v.text)
                .padding(14)
            Label(t(covers ? "Važi za trenutnu verziju dokumenta" : "Dat na raniju verziju dokumenta"),
                  systemImage: covers ? "checkmark.circle.fill" : "clock.arrow.circlepath")
                .font(.caption.weight(.medium)).foregroundStyle(covers ? Color.green : Color.secondary)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill((covers ? Color.green : Color.secondary).opacity(0.12)))
                .padding(.horizontal, 14).padding(.bottom, 12)
            Divider()
            VStack(spacing: 0) {
                row(s.isDocumentTimestamp ? "Izdao žig" : "Potpisao", s.signer)
                if !s.issuer.isEmpty { row("Izdavalac sertifikata", s.issuer) }
                if let d = s.signedAt { row("Vreme", Self.time(d) + (s.timeSource == .timestamp ? " (vremenski žig)" : s.timeSource == .signerClock ? " (prema satu na računaru potpisnika)" : "")) }
                if s.qualified { row("Vrsta", "Kvalifikovani elektronski potpis") }
                if let r = s.reason { row("Razlog", r) }
                row("Obuhvata", s.coverage == .wholeDocument ? "Ceo dokument"
                    : s.coverage == .laterSignatures ? "Dokument do ovog potpisa; posle je dodat još jedan potpis, sadržaj nije menjan"
                    : s.coverage == .laterChanges ? "Dokument do ovog potpisa; posle su dodati komentari, popunjena polja ili drugi podaci, strane nisu menjane"
                    : "Dokument do ovog potpisa; posle je menjan sadržaj strana")
                if let c = s.changedAt { row("Izmenjen posle potpisa", Self.time(c) + " (prema podacima u fajlu)") }
                if let p = s.certification {
                    row("Zaštita", p == 1 ? "Overen dokument: izmene nisu dozvoljene"
                        : p == 2 ? "Overen dokument: dozvoljeni su samo novi potpisi"
                        : "Overen dokument: dozvoljeni su potpisi, polja i komentari")
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(.background.secondary))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
    }

    private func verdict(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 4) {
                Text(t(title)).font(.headline)
                Text(t(text)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(t(label)).foregroundStyle(.secondary).frame(width: 170, alignment: .leading)
            Text(t(value)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    /// Plain-language verdict, worst problem first.
    static func verdict(_ s: PDFSignature) -> (icon: String, color: Color, title: String, text: String) {
        let what = s.isDocumentTimestamp ? "Vremenski žig" : "Potpis"
        switch (s.integrity, s.trust) {
        case (.unreadable, _):
            return ("questionmark.circle.fill", .orange, "\(what) ne može da se pročita", "Format potpisa nije podržan ili je potpis oštećen.")
        case (.broken, _):
            return ("xmark.octagon.fill", .red, "Dokument je menjan posle potpisa",
                    "\(what) ne odgovara sadržaju fajla. Ne oslanjajte se na ovaj dokument; tražite od pošiljaoca original.")
        case _ where s.coverage == .contentChanged:
            return ("xmark.octagon.fill", .red, "Sadržaj je menjan posle potpisa",
                    "Strane dokumenta se razlikuju od verzije koja je potpisana. Ne oslanjajte se na ovaj dokument; tražite od pošiljaoca original.")
        case _ where s.breaksCertification:
            return ("xmark.octagon.fill", .red, "Overen dokument je menjan",
                    s.certification == 1 ? "Overa ne dozvoljava nikakve izmene. Posle overe je dokument dopunjen."
                        : "Overa dozvoljava samo nove potpise. Posle overe su dodati komentari, popunjena polja ili drugi podaci.")
        case (_, .revoked):
            return ("xmark.octagon.fill", .red, "Sertifikat potpisnika je opozvan", "Izdavalac je opozvao sertifikat kojim je dokument potpisan.")
        case (_, .invalid):
            return ("exclamationmark.triangle.fill", .orange, "Sertifikat potpisnika nije važeći",
                    "Dokument nije menjan, ali sertifikat nije važio ili ne može da se proveri.")
        case (_, .unknownIssuer):
            return ("exclamationmark.triangle.fill", .orange, "\(what) je ispravan, ali izdavalac nije poznat",
                    "Dokument nije menjan posle potpisa, ali aplikacija ne može da potvrdi ko je izdao sertifikat. Prepoznaje MUP (lična karta), eID (potpis u oblaku) i Poštu.")
        default:
            if s.coverage == .laterChanges {
                return ("exclamationmark.triangle.fill", .orange, "Dokument je dopunjen posle potpisa",
                        "Potpisani deo nije menjan, ali kasnije dopune nisu potpisane. Najčešće su to komentari ili popunjena polja. Ako niste sigurni, tražite od pošiljaoca original.")
            }
            let expired = s.trust == .trustedAtSigningTime ? " Sertifikat je u međuvremenu istekao, ali je važio u vreme potpisa." : ""
            let sealed = s.certification == nil ? "" : " Dokument je overen tako da sadržaj ne može da se menja."
            let more = s.coverage == .laterSignatures ? " Posle ovog potpisa je dodat još jedan potpis." : ""
            return ("checkmark.seal.fill", .green, "\(what) je ispravan", "Dokument nije menjan posle potpisivanja." + more + sealed + expired)
        }
    }

    static func time(_ d: Date) -> String {
        d.formatted(Date.VerbatimFormatStyle(format: "\(day: .twoDigits).\(month: .twoDigits).\(year: .defaultDigits). u \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                                             timeZone: .current, calendar: .current))
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let u = panel.url else { return }
        Task { await check(u) }
    }

    private func check(_ url: URL) async {
        working = true
        file = url
        // Revocation checks can go to the network: keep them off the main thread.
        results = await Task.detached(priority: .userInitiated) {
            (try? Data(contentsOf: url)).map { PDFSignatureCheck.check($0) } ?? []
        }.value
        working = false
    }
}
