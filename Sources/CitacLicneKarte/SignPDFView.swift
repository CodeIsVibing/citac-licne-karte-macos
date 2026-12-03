import SwiftUI
import UniformTypeIdentifiers

/// "Potpiši PDF": signs one or more documents with the certificate on the ID card in the reader.
/// PDFs are signed as they are; text documents (Word, ODT, RTF, TXT, HTML) are first turned into PDF.
/// The app talks to the card itself (same APDUs as the driver), asks for the PIN once for the whole
/// batch and never sends it when one try is left. A PIN error stops the batch at once.
/// Originals are never changed: each signed copy is saved next to its original as "<name>-potpisan.pdf".
struct SignPDFView: View {
    @EnvironmentObject var monitor: CardMonitor
    @State private var files: [URL] = []
    @State private var pin = ""
    @AppStorage("signReason") private var reason = ""   // remembered: usually the same every time
    @State private var progress: (done: Int, total: Int)?
    @State private var error: String?
    @State private var results: [Outcome] = []
    @State private var dropHover = false
    @AppStorage("visibleSignature") private var visible = true
    @AppStorage("signTimestamp") private var timestamp = true

    struct Outcome: Identifiable {
        let id = UUID()
        let source: URL
        let saved: URL?
        let check: PDFSignature?
        let failure: String?
        var ok: Bool { saved != nil && check?.allGood == true }
    }

    static let allowed = ["pdf"] + Output.textTypes
    private static func isPDF(_ u: URL) -> Bool { u.pathExtension.lowercased() == "pdf" }

    private var card: CardDocument? {
        guard let d = monitor.current, d.kind != .medical, d.kind != .vehicle else { return nil }
        return d
    }
    private var cert: CertInfo? { card?.signingCertificate }
    private var tries: Int? { monitor.pinTries }
    private var working: Bool { progress != nil }
    private var canSign: Bool {
        !files.isEmpty && cert != nil && CardReader.validPIN(pin) && !working && (tries ?? 3) > 1
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Potpiši dokumente")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                    Text(t("Potpišite jedan ili više dokumenata sertifikatom sa lične karte, jednim PIN-om. Originali ostaju nepromenjeni, a potpisane kopije se čuvaju pored njih."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                step(1, files.count > 1 ? "Dokumenti (\(files.count))" : "Dokument") { documentStep }
                step(2, "Lična karta") { cardStep }
                step(3, "PIN") { pinStep }
                if let error {
                    Label(t(error), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                if !results.isEmpty { resultView }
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
        VStack(alignment: .leading, spacing: 8) {
        fileBox
            if files.contains(where: { !Self.isPDF($0) }) {
                Text(t("Složen raspored iz Word-a (tabele, zaglavlja, slike) posle pretvaranja može izgledati drugačije. Pre slanja otvorite potpisanu kopiju i proverite je."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var fileBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            if files.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "doc.badge.plus").font(.title2).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("Prevucite dokumente ovde ili ih izaberite")).foregroundStyle(.secondary)
                        Text(t("PDF, Word (.docx, .doc), OpenDocument (.odt), RTF, TXT, Markdown i HTML"))
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 8)
                    Button(t("Izaberi…")) { choose() }.buttonStyle(SoftButtonStyle())
                        .help(t("Izaberite PDF, Word, RTF, TXT ili HTML dokument. Možete i da ga prevučete ovde."))
                }
                .padding(12)
            } else {
                ForEach(Array(files.enumerated()), id: \.element) { i, f in
                    if i > 0 { Divider().padding(.leading, 44) }
                    HStack(spacing: 10) {
                        Image(systemName: Self.isPDF(f) ? "doc.richtext" : "doc.text").foregroundStyle(.secondary).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            if !Self.isPDF(f) {
                                Text(t("Biće pretvoren u PDF pa potpisan")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Button { files.removeAll { $0 == f }; results = [] } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.tertiary).help(t("Ukloni sa spiska"))
                            .disabled(working)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
                Divider()
                HStack {
                    Button { choose() } label: { Label(t("Dodaj još…"), systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(Color.brand).disabled(working)
                        .help(t("Dodaje još dokumenata; svi se potpisuju jednim PIN-om."))
                    Spacer()
                    Button(t("Isprazni spisak")) { files = []; results = [] }
                        .buttonStyle(.plain).foregroundStyle(.secondary).disabled(working)
                }
                .font(.callout).padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(dropHover ? Color.brand.opacity(0.08) : Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(dropHover ? Color.brand : Color.secondary.opacity(0.3),
                                                                 style: StrokeStyle(lineWidth: 1, dash: files.isEmpty ? [5, 4] : [])))
        .animation(.easeOut(duration: 0.3), value: dropHover)
        .dropDestination(for: URL.self) { urls, _ in
            add(urls)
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
                    .help(t("PIN lične karte, od 4 do 8 cifara. Ne čuva se nigde."))
                    .onChange(of: pin) { _, v in
                        let digits = String(v.filter(\.isNumber).prefix(8))
                        if digits != v { pin = digits }
                    }
                    .onSubmit { if canSign { Task { await sign() } } }
                Button { Task { await sign() } } label: {
                    Label(t(files.count > 1 ? "Potpiši sve (\(files.count))" : "Potpiši"), systemImage: "signature")
                }
                .buttonStyle(SoftButtonStyle(prominent: true)).disabled(!canSign)
                .help(t("Potpisuje izabrane dokumente. Originali ostaju nepromenjeni, a potpisane kopije se čuvaju pored njih."))
                if let progress {
                    ProgressView().controlSize(.small)
                    if progress.total > 1 {
                        Text(t("Potpisujem \(min(progress.done + 1, progress.total)) od \(progress.total)…"))
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            TextField(t("Razlog potpisa (nije obavezno), npr. Saglasan sa sadržajem"), text: $reason)
                .textFieldStyle(.roundedBorder).frame(maxWidth: 420)
                .help(t("Upisuje se u potpis i vidi se pri proveri potpisa."))
            Toggle(t("Prikaži potpis na stranici"), isOn: $visible)
                .toggleStyle(.checkbox)
                .help(t("Pečat sa imenom, datumom i vrstom potpisa, dole desno na poslednjoj strani. Vidi se u svakom programu i na papiru."))
            Toggle(t("Dodaj vremenski žig (potrebna internet veza)"), isOn: $timestamp)
                .toggleStyle(.checkbox)
                .help(t("Nezavisna služba potvrđuje tačno vreme potpisa, pa potpis ostaje proverljiv i posle isteka sertifikata. Šalje se samo otisak potpisa, ne i dokument."))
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

    private var resultView: some View {
        let saved = results.compactMap(\.saved)
        let allOK = results.allSatisfy(\.ok)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: allOK ? "checkmark.seal.fill" : "exclamationmark.triangle.fill").font(.title2).foregroundStyle(allOK ? .green : .orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(t(allOK ? (results.count > 1 ? "Svi dokumenti su potpisani (\(results.count))" : "Uspešno potpisano")
                                 : "Potpisano \(results.filter(\.ok).count) od \(results.count)")).font(.headline)
                    Text(t(allOK ? "Aplikacija je proverila svaku potpisanu kopiju: potpis je ispravan i obuhvata ceo dokument. Originali su ostali nepromenjeni, u istim folderima."
                                 : "Dokumenti sa napomenom su navedeni ispod. Originali su ostali nepromenjeni."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(results) { r in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: r.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(r.ok ? .green : .orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.saved?.lastPathComponent ?? r.source.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            if let f = r.failure {
                                Text(t(f)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            } else if !r.ok, let c = r.check {
                                Text(t(VerifyView.verdict(c).text)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            } else if timestamp, r.check?.timeSource != .timestamp {
                                Text(t("Bez vremenskog žiga: služba za žig nije bila dostupna. Potpis je ispravan.")).font(.caption).foregroundStyle(.secondary)
                            } else if r.check?.timeSource == .timestamp {
                                Text(t("Vreme potpisa potvrđeno vremenskim žigom.")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .font(.callout)
            if !saved.isEmpty {
                HStack(spacing: 8) {
                    Button(t(saved.count > 1 ? "Prikaži potpisane kopije u Finderu" : "Prikaži potpisanu kopiju u Finderu")) {
                        NSWorkspace.shared.activateFileViewerSelecting(saved)
                    }
                    .buttonStyle(SoftButtonStyle(prominent: true))
                    if saved.count == 1 {
                        Button(t("Otvori potpisanu kopiju")) { NSWorkspace.shared.open(saved[0]) }.buttonStyle(SoftButtonStyle())
                    }
                }
            }
            Text(t(visible ? "Pečat na poslednjoj strani se vidi u svakom programu i na papiru. Proveru potpisa prikazuju Adobe Reader i „Provera potpisa“."
                           : "Potpis je u samom fajlu. Vidi se u Adobe Reader-u i u „Provera potpisa“; Preview ga ne prikazuje."))
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill((allOK ? Color.green : Color.orange).opacity(0.08)))
    }

    // MARK: Actions

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.allowed.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = License.shared.allows(.batchSign)
        guard panel.runModal() == .OK else { return }
        _ = add(panel.urls)
    }

    /// Adds supported files, skipping duplicates. Returns false when none was supported.
    private func add(_ urls: [URL]) -> Bool {
        let ok = urls.filter { Self.allowed.contains($0.pathExtension.lowercased()) }
        guard !ok.isEmpty, !working else { return false }
        results = []; error = nil
        // More than one document at a time is in the Poslovni package
        if !License.shared.allows(.batchSign) {
            files = [ok[0]]
            if ok.count > 1 { error = "Potpis više dokumenata odjednom je u paketu Poslovni. Izabran je prvi dokument." }
            return true
        }
        files += ok.filter { !files.contains($0) }
        return true
    }

    private func sign() async {
        guard !files.isEmpty, let cert else { return }
        let batch = files
        progress = (0, batch.count); error = nil; results = []
        defer { progress = nil; pin = "" }
        let enteredPIN = pin
        do {
            // Which key file belongs to the signing certificate: read from the card in the reader.
            let ids = try await monitor.withCard { try await $0.identities() }
            guard let keyFile = ids.first(where: { $0.cert.der == cert.der })?.keyFile else {
                throw CardError.io("ključ za sertifikat")
            }
            for (i, file) in batch.enumerated() {
                progress = (i, batch.count)
                do {
                    let original = Self.isPDF(file) ? try Data(contentsOf: file) : try Output.pdf(fromDocument: file)
                    let stamp = visible ? SignatureStamp.lines(name: cert.subject, qualified: cert.nonRepudiation == true && cert.qualified) : nil
                    let signed = try await PDFSigner.sign(original, certificate: cert.der, name: cert.subject,
                                                          reason: reason.trimmingCharacters(in: .whitespaces), location: nil, stamp: stamp,
                                                          timestamp: timestamp) { block in
                        try await monitor.withCard { try await $0.signRaw(block, keyFile: keyFile, pin: enteredPIN) }
                    }
                    monitor.pinTries = 3   // a correct PIN resets the counter
                    let out = Self.outputURL(for: file)
                    try signed.pdf.write(to: out, options: .withoutOverwriting)
                    results.append(Outcome(source: file, saved: out, check: signed.check, failure: nil))
                } catch let e as CardError {
                    throw e   // PIN or card problem: stop the whole batch, never retry the PIN
                } catch {
                    results.append(Outcome(source: file, saved: nil, check: nil, failure: error.localizedDescription))
                }
            }
            files.removeAll { f in results.contains { $0.source == f && $0.saved != nil } }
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
