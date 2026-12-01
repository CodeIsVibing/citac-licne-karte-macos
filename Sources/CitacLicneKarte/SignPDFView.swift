import SwiftUI

/// "Potpiši PDF": signs a PDF with the certificate on the ID card in the reader.
/// The app talks to the card itself (same APDUs as the driver), asks for the PIN in its own
/// field and never sends it when one try is left. The original file is never changed:
/// the signed copy is saved next to it as "<name>-potpisan.pdf".
struct SignPDFView: View {
    @EnvironmentObject var monitor: CardMonitor
    @State private var file: URL?
    @State private var pin = ""
    @State private var reason = ""
    @State private var working = false
    @State private var error: String?
    @State private var saved: (URL, PDFSignature?)?
    @State private var dropHover = false

    private var card: CardDocument? {
        guard let d = monitor.current, d.kind != .medical, d.kind != .vehicle else { return nil }
        return d
    }
    private var cert: CertInfo? { card?.signingCertificate }
    private var tries: Int? { monitor.pinTries }
    private var canSign: Bool {
        file != nil && cert != nil && CardReader.validPIN(pin) && !working && (tries ?? 3) > 1
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Potpiši PDF")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Potpišite PDF sertifikatom sa lične karte. Original ostaje nepromenjen, a potpisana kopija se čuva pored njega."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                step(1, "Dokument") { documentStep }
                step(2, "Lična karta") { cardStep }
                step(3, "PIN") { pinStep }
                if let error {
                    Label(t(error), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                if let (url, check) = saved { result(url, check) }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    // MARK: Steps

    private func step<C: View>(_ n: Int, _ title: String, @ViewBuilder content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(t("\(n)")).font(.callout.weight(.semibold).monospacedDigit())
                .frame(width: 24, height: 24).background(Circle().fill(.quaternary))
            VStack(alignment: .leading, spacing: 8) {
                Text(t(title)).font(.headline)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var documentStep: some View {
        HStack(spacing: 12) {
            Image(systemName: file == nil ? "doc.badge.plus" : "doc.richtext").font(.title2).foregroundStyle(.secondary)
            Text(t(file?.lastPathComponent ?? "Prevucite PDF ovde ili ga izaberite")).lineLimit(1)
                .foregroundStyle(file == nil ? .secondary : .primary)
            Spacer(minLength: 8)
            Button(t(file == nil ? "Izaberi PDF…" : "Promeni…")) { choose() }.buttonStyle(SoftButtonStyle())
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(dropHover ? Color.brand.opacity(0.08) : Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(dropHover ? Color.brand : Color.secondary.opacity(0.3),
                                                                 style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .animation(.easeOut(duration: 0.3), value: dropHover)
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return false }
            select(u)
            return true
        } isTargeted: { dropHover = $0 }
    }

    @ViewBuilder private var cardStep: some View {
        if let card, let cert {
            VStack(alignment: .leading, spacing: 4) {
                Text(t(card.fullName)).font(.body.weight(.medium))
                Text(t("Sertifikat važi do \(cert.expiryText) · \(cert.issuer)")).font(.callout).foregroundStyle(.secondary)
                if cert.daysLeft < 0 {
                    Label(t("Sertifikat je istekao. Potpis ne bi bio važeći."), systemImage: "xmark.octagon.fill").font(.callout).foregroundStyle(.red)
                } else if cert.nonRepudiation == true && cert.qualified {
                    Label(t("Kvalifikovani elektronski potpis: ista pravna snaga kao svojeručni."), systemImage: "checkmark.seal.fill")
                        .font(.callout).foregroundStyle(.green)
                } else {
                    Label(t("Sertifikat na ovoj kartici je namenjen prijavi. Potpis će biti tehnički ispravan, ali možda ne i kvalifikovan. Za kvalifikovani potpis bez rizika koristite potpis u oblaku (Elektronski potpis)."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if card != nil {
            Label(t("Čitam sertifikat sa kartice…"), systemImage: "hourglass").foregroundStyle(.secondary)
        } else {
            Label(t("Ubacite ličnu kartu u čitač."), systemImage: "creditcard").foregroundStyle(.orange)
        }
    }

    @ViewBuilder private var pinStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SecureField(t("PIN lične karte"), text: $pin)
                    .textFieldStyle(.roundedBorder).font(.title3.monospacedDigit()).frame(width: 180)
                    .onChange(of: pin) { _, v in
                        let digits = String(v.filter(\.isNumber).prefix(8))
                        if digits != v { pin = digits }
                    }
                    .onSubmit { if canSign { Task { await sign() } } }
                Button { Task { await sign() } } label: { Label(t("Potpiši"), systemImage: "signature") }
                    .buttonStyle(SoftButtonStyle(prominent: true)).disabled(!canSign)
                if working { ProgressView().controlSize(.small) }
            }
            TextField(t("Razlog potpisa (nije obavezno), npr. Saglasan sa sadržajem"), text: $reason)
                .textFieldStyle(.roundedBorder).frame(maxWidth: 420)
            if let n = tries {
                if n <= 1 {
                    Text(t(n == 0 ? "PIN je zaključan. Otključava se u policijskoj upravi."
                                : "Ostao je 1 pokušaj. Aplikacija ga ne koristi; tačan PIN unesite u „Promena PIN-a“, to vraća brojač na 3."))
                        .font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if n == 2 {
                    Text(t("Preostala su 2 pokušaja. Proverite PIN pre potpisivanja.")).font(.callout).foregroundStyle(.orange)
                }
            }
        }
    }

    private func result(_ url: URL, _ check: PDFSignature?) -> some View {
        let ok = check?.allGood == true
        let kind = check?.qualified == true ? "kvalifikovani elektronski potpis" : "elektronski potpis"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill").font(.title2).foregroundStyle(ok ? .green : .orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t(ok ? "Uspešno potpisano" : "Potpisano, uz napomenu")).font(.headline)
                    Text(t(ok ? "Aplikacija je proverila potpisan fajl: \(kind) je ispravan i obuhvata ceo dokument."
                              : (check.map { VerifyView.verdict($0).text } ?? "Proverite fajl u „Provera potpisa“.")))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Label { Text(t("Potpisana kopija: ")) + Text(url.lastPathComponent).bold() } icon: { Image(systemName: "doc.badge.checkmark") }
                Label(t("Original „\(file?.lastPathComponent ?? "")“ je ostao nepromenjen, u istom folderu."), systemImage: "doc")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            HStack(spacing: 8) {
                Button(t("Prikaži potpisanu kopiju u Finderu")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                Button(t("Otvori potpisanu kopiju")) { NSWorkspace.shared.open(url) }.buttonStyle(SoftButtonStyle())
            }
            Text(t("Potpis je u samom fajlu. Vidi se u Adobe Reader-u i u „Provera potpisa“; Preview ga ne prikazuje."))
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill((ok ? Color.green : Color.orange).opacity(0.08)))
    }

    // MARK: Actions

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let u = panel.url else { return }
        select(u)
    }

    private func select(_ u: URL) {
        file = u; saved = nil; error = nil
    }

    private func sign() async {
        guard let file, let cert else { return }
        working = true; error = nil; saved = nil
        defer { working = false; pin = "" }
        let enteredPIN = pin
        do {
            let original = try Data(contentsOf: file)
            // Which key file belongs to the signing certificate: read from the card in the reader.
            let ids = try await monitor.withCard { try await $0.identities() }
            guard let keyFile = ids.first(where: { $0.cert.der == cert.der })?.keyFile else {
                throw CardError.io("ključ za sertifikat")
            }
            let signed = try await PDFSigner.sign(original, certificate: cert.der, name: cert.subject,
                                                  reason: reason.trimmingCharacters(in: .whitespaces), location: nil) { block in
                try await monitor.withCard { try await $0.signRaw(block, keyFile: keyFile, pin: enteredPIN) }
            }
            monitor.pinTries = 3   // a correct PIN resets the counter
            let out = Self.outputURL(for: file)
            try signed.pdf.write(to: out, options: .withoutOverwriting)
            saved = (out, signed.check)
        } catch CardError.pinWrong(let n) {
            monitor.pinTries = n
            error = CardError.pinWrong(triesLeft: n).localizedDescription
        } catch CardError.pinBlocked {
            monitor.pinTries = 0
            error = CardError.pinBlocked.localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// "<name>-potpisan.pdf" next to the original, numbered when it exists.
    static func outputURL(for file: URL) -> URL {
        let dir = file.deletingLastPathComponent(), base = file.deletingPathExtension().lastPathComponent
        var url = dir.appendingPathComponent("\(base)-potpisan.pdf"), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base)-potpisan-\(n).pdf"); n += 1
        }
        return url
    }
}
