import CryptoKit
import Foundation
import PDFKit
import Security

/// One signature found in a PDF, with what the app could verify about it.
struct PDFSignature: Identifiable {
    enum Integrity { case intact, broken, unreadable }
    enum Trust: Equatable { case trusted, trustedAtSigningTime, unknownIssuer, revoked, invalid }
    /// What happened after this signature: nothing, only more signatures, comments or form fields,
    /// or a change of the pages themselves (text or picture differs from the signed version).
    enum Coverage { case wholeDocument, laterSignatures, laterChanges, contentChanged }
    enum TimeSource { case timestamp, signerClock }

    let id = UUID()
    let isDocumentTimestamp: Bool
    let signer: String
    let issuer: String
    /// Qualified certificate (qcStatements) from a Serbian qualified trust service provider.
    let qualified: Bool
    let signedAt: Date?
    let timeSource: TimeSource?
    let integrity: Integrity
    let trust: Trust
    let coverage: Coverage
    let reason: String?
    /// Certification (DocMDP) level of this signature: 1 no changes, 2 new signatures only, 3 also fields and comments.
    var certification: Int? = nil
    /// Last modification date written in the file, when the file was changed after this signature.
    var changedAt: Date? = nil

    /// A later change the certification does not allow.
    var breaksCertification: Bool {
        guard let p = certification else { return false }
        switch coverage {
        case .wholeDocument: return false
        case .laterSignatures: return p == 1
        case .laterChanges: return p <= 2
        case .contentChanged: return true
        }
    }

    var allGood: Bool {
        integrity == .intact && (trust == .trusted || trust == .trustedAtSigningTime)
            && (coverage == .wholeDocument || coverage == .laterSignatures) && !breaksCertification
    }
}

/// Verifies PDF signatures with the macOS Security framework only (CMS + SecTrust).
/// Signed bytes come from /ByteRange, the CMS blob from the /Contents hex string between them.
/// Trust anchors are the Serbian qualified issuers in TrustAnchors plus the system roots.
enum PDFSignatureCheck {
    struct Range { let a, b, c, d: Int }

    static func check(_ pdf: Data, extraAnchors: [SecCertificate] = []) -> [PDFSignature] {
        let ranges = byteRanges(pdf)
        let roots = TrustAnchors.roots.compactMap(cert) + extraAnchors
        let intermediates = TrustAnchors.intermediates.compactMap(cert)
        let fileEnd = pdf.count
        let final = ranges.contains { $0.c + $0.d != fileEnd } ? PDFDocument(data: pdf) : nil
        let modDate = lastModDate(pdf)

        return ranges.compactMap { r in
            let signed = pdf.subdata(in: r.a..<r.a + r.b) + pdf.subdata(in: r.c..<r.c + r.d)
            guard let der = hex(pdf.subdata(in: r.b + 1..<r.c - 1)) else { return nil }
            let dict = dictionaryText(pdf, around: r)
            let isTS = dict.contains("/ETSI.RFC3161")
            // The file up to the end of the signed range is the document as it was signed
            let coverage: PDFSignature.Coverage = r.c + r.d == fileEnd ? .wholeDocument
                : revisionChange(pdf.prefix(r.c + r.d), final, laterSignature: ranges.contains { $0.c > r.c })
            guard var sig = verify(der: der, signed: signed, isTimestamp: isTS, dict: dict, coverage: coverage,
                                   roots: roots, intermediates: intermediates) else { return nil }
            if dict.contains("/DocMDP") {
                let p = dict.range(of: #"/P\s+[123]\b"#, options: .regularExpression).flatMap { Int(dict[$0].suffix(1)) }
                sig.certification = p ?? 2
            }
            if coverage != .wholeDocument, let m = modDate, m > (sig.signedAt ?? .distantPast) { sig.changedAt = m }
            return sig
        }
    }

    /// Compares the signed version with the current file, page by page: text, size and a small
    /// picture of the page without annotations. Signature fields added later do not count.
    /// Unchanged pages count as "only signatures added" when a later signature exists; otherwise
    /// something else was appended (metadata, fields) and it is reported as a change.
    static func revisionChange(_ earlier: Data, _ final: PDFDocument?, laterSignature: Bool) -> PDFSignature.Coverage {
        guard let old = PDFDocument(data: earlier), let new = final, old.pageCount == new.pageCount else { return .contentChanged }
        var otherAnnotations = false
        for i in 0..<old.pageCount {
            guard let a = old.page(at: i), let b = new.page(at: i) else { return .contentChanged }
            if a.string != b.string || a.bounds(for: .mediaBox) != b.bounds(for: .mediaBox) || a.rotation != b.rotation {
                return .contentChanged
            }
            // ponytail: pictures compared for the first 50 pages only; text and size are checked on all
            if i < 50, picture(a) != picture(b) { return .contentChanged }
            let key = { (p: PDFPage) in
                p.annotations.filter { $0.widgetFieldType != .signature }
                    .map { "\($0.type ?? "")|\($0.widgetStringValue ?? "")|\($0.contents ?? "")|\($0.bounds)" }
            }
            if key(a) != key(b) { otherAnnotations = true }
        }
        return otherAnnotations || !laterSignature ? .laterChanges : .laterSignatures
    }

    /// Grayscale picture of the page content, 200 px wide, annotations hidden.
    static func picture(_ page: PDFPage) -> Data {
        let box = page.bounds(for: .mediaBox)
        let scale = 200 / max(box.width, 1)
        let w = 200, h = max(1, Int(box.height * scale))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return Data() }
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: scale, y: scale)
        let shown = page.displaysAnnotations
        page.displaysAnnotations = false
        page.draw(with: .mediaBox, to: ctx)
        page.displaysAnnotations = shown
        return ctx.data.map { Data(bytes: $0, count: w * h) } ?? Data()
    }

    /// The last /ModDate written in the file (the newest document information).
    static func lastModDate(_ pdf: Data) -> Date? {
        guard let k = pdf.range(of: Data("/ModDate".utf8), options: .backwards) else { return nil }
        let text = String(decoding: pdf[k.lowerBound..<min(pdf.count, k.lowerBound + 80)], as: UTF8.self)
        return field(text, "ModDate").flatMap(pdfDate)
    }

    // MARK: Parsing

    /// Every well-formed /ByteRange [0 b c d] whose gap is exactly one hex string.
    static func byteRanges(_ pdf: Data) -> [Range] {
        var out: [Range] = []
        var from = pdf.startIndex
        let key = Data("/ByteRange".utf8)
        while let k = pdf.range(of: key, in: from..<pdf.endIndex) {
            from = k.upperBound
            guard let lb = pdf[k.upperBound..<min(k.upperBound + 16, pdf.endIndex)].firstIndex(of: UInt8(ascii: "[")),
                  let rb = pdf[lb..<min(lb + 80, pdf.endIndex)].firstIndex(of: UInt8(ascii: "]")) else { continue }
            let n = String(decoding: pdf[lb + 1..<rb], as: UTF8.self).split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
            guard n.count == 4, n[0] == 0, n[1] > 1, n[2] > n[1] + 1, n[3] >= 0, n[2] + n[3] <= pdf.count,
                  pdf[n[1]] == UInt8(ascii: "<"), pdf[n[2] - 1] == UInt8(ascii: ">"),
                  !out.contains(where: { $0.b == n[1] && $0.c == n[2] }) else { continue }
            out.append(Range(a: n[0], b: n[1], c: n[2], d: n[3]))
        }
        return out.sorted { $0.c < $1.c }
    }

    static func hex(_ d: Data) -> Data? {
        var out = Data(capacity: d.count / 2), hi: UInt8?
        for ch in d {
            let v: UInt8
            switch ch {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): v = ch - 48
            case UInt8(ascii: "a")...UInt8(ascii: "f"): v = ch - 87
            case UInt8(ascii: "A")...UInt8(ascii: "F"): v = ch - 55
            case 9, 10, 12, 13, 32: continue
            default: return nil
            }
            if let h = hi { out.append(h << 4 | v); hi = nil } else { hi = v }
        }
        // Trailing zero padding after the DER is normal; CMS ignores it.
        return out.isEmpty ? nil : out
    }

    /// Text of the signature dictionary (object around the byte-range gap), without the hex blob.
    static func dictionaryText(_ pdf: Data, around r: Range) -> String {
        let start = pdf.range(of: Data(" obj".utf8), options: .backwards, in: max(0, r.b - 8192)..<r.b)?.upperBound ?? max(0, r.b - 2048)
        let end = pdf.range(of: Data("endobj".utf8), in: r.c..<min(pdf.count, r.c + 8192))?.lowerBound ?? min(pdf.count, r.c + 2048)
        return String(decoding: pdf[start..<r.b] + pdf[r.c..<end], as: UTF8.self)
    }

    /// PDF date "D:YYYYMMDDHHmmSS+01'00'" (later parts optional).
    static func pdfDate(_ s: String) -> Date? {
        guard let m = s.range(of: #"D:(\d{4})(\d{2})?(\d{2})?(\d{2})?(\d{2})?(\d{2})?([Z+\-])?(\d{2})?'?(\d{2})?"#, options: .regularExpression) else { return nil }
        let t = String(s[m].dropFirst(2))
        func num(_ from: Int, _ len: Int, _ def: Int) -> Int {
            let ch = Array(t)
            guard ch.count >= from + len, let v = Int(String(ch[from..<from + len])) else { return def }
            return v
        }
        var c = DateComponents(year: num(0, 4, 0), month: num(4, 2, 1), day: num(6, 2, 1), hour: num(8, 2, 0), minute: num(10, 2, 0), second: num(12, 2, 0))
        let ch = Array(t)
        if ch.count > 14 {
            let sign = ch[14] == "-" ? -1 : 1
            let tz = ch[14] == "Z" ? 0 : sign * (num(15, 2, 0) * 3600 + num(18, 2, 0) * 60)
            c.timeZone = TimeZone(secondsFromGMT: tz)
        } else {
            c.timeZone = .current
        }
        return Calendar(identifier: .gregorian).date(from: c)
    }

    static func field(_ dict: String, _ key: String) -> String? {
        guard let r = dict.range(of: "/\(key)\\s*\\(([^)]*)\\)", options: .regularExpression) else { return nil }
        let raw = dict[r]
        guard let open = raw.firstIndex(of: "(") else { return nil }
        let v = unescape(String(raw[raw.index(after: open)..<raw.index(before: raw.endIndex)]))
        return v.isEmpty ? nil : v
    }

    /// PDF literal string escapes: \ddd (octal), \n \r \t \b \f \( \) \\.
    static func unescape(_ s: String) -> String {
        var out: [UInt8] = [], b = Array(s.utf8), i = 0
        while i < b.count {
            guard b[i] == UInt8(ascii: "\\"), i + 1 < b.count else { out.append(b[i]); i += 1; continue }
            let n = b[i + 1]
            if (48...55).contains(n) {
                var v = 0, j = i + 1
                while j < b.count, j < i + 4, (48...55).contains(b[j]) { v = v * 8 + Int(b[j] - 48); j += 1 }
                out.append(UInt8(v & 0xFF)); i = j
            } else {
                let map: [UInt8: UInt8] = [110: 10, 114: 13, 116: 9, 98: 8, 102: 12]
                out.append(map[n] ?? n); i += 2
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func cert(_ b64: String) -> SecCertificate? {
        Data(base64Encoded: b64).flatMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    }

    // MARK: Verification

    private static func verify(der: Data, signed: Data, isTimestamp: Bool, dict: String, coverage: PDFSignature.Coverage,
                               roots: [SecCertificate], intermediates: [SecCertificate]) -> PDFSignature? {
        var decoder: CMSDecoder?
        guard CMSDecoderCreate(&decoder) == errSecSuccess, let dec = decoder else { return nil }
        let fed = der.withUnsafeBytes { CMSDecoderUpdateMessage(dec, $0.baseAddress!, der.count) }
        // A document timestamp signs a TSTInfo that carries the document hash; a normal signature is detached.
        if !isTimestamp { CMSDecoderSetDetachedContent(dec, signed as CFData) }
        guard fed == errSecSuccess, CMSDecoderFinalizeMessage(dec) == errSecSuccess else {
            return PDFSignature(isDocumentTimestamp: isTimestamp, signer: "Nepoznat potpisnik", issuer: "", qualified: false,
                                signedAt: nil, timeSource: nil, integrity: .unreadable, trust: .invalid, coverage: coverage, reason: nil)
        }

        var status = CMSSignerStatus.unsigned
        CMSDecoderCopySignerStatus(dec, 0, SecPolicyCreateBasicX509(), false, &status, nil, nil)
        var integrity: PDFSignature.Integrity = status == .valid ? .intact : status == .invalidSignature ? .broken : .unreadable
        if isTimestamp, integrity == .intact {
            var content: CFData?
            CMSDecoderCopyContent(dec, &content)
            let tst = (content as Data?) ?? Data()
            let digests = [Data(SHA256.hash(data: signed)), Data(SHA384.hash(data: signed)), Data(SHA512.hash(data: signed))]
            if !digests.contains(where: { tst.range(of: $0) != nil }) { integrity = .broken }
        }

        var leaf: SecCertificate?
        CMSDecoderCopySignerCert(dec, 0, &leaf)
        let info = leaf.flatMap { CertInfo(der: SecCertificateCopyData($0) as Data) }

        var signedAt: Date?, source: PDFSignature.TimeSource?
        var t: CFAbsoluteTime = 0
        if CMSDecoderCopySignerTimestamp(dec, 0, &t) == errSecSuccess {
            signedAt = Date(timeIntervalSinceReferenceDate: t); source = .timestamp
        } else if CMSDecoderCopySignerSigningTime(dec, 0, &t) == errSecSuccess {
            signedAt = Date(timeIntervalSinceReferenceDate: t); source = .signerClock
        } else if let m = field(dict, "M").flatMap(pdfDate) {
            signedAt = m; source = .signerClock
        }
        if isTimestamp, signedAt == nil { signedAt = field(dict, "M").flatMap(pdfDate) }

        var embedded: CFArray?
        CMSDecoderCopyAllCerts(dec, &embedded)
        var trust: PDFSignature.Trust = .invalid
        var serbianRoot = false
        if let leaf {
            (trust, serbianRoot) = evaluate(leaf: leaf, others: ((embedded as? [SecCertificate]) ?? []) + intermediates,
                                            roots: roots, signedAt: signedAt)
        }

        return PDFSignature(isDocumentTimestamp: isTimestamp,
                            signer: info?.subject ?? "Nepoznat potpisnik",
                            issuer: info?.issuer ?? "",
                            qualified: (info?.qualified ?? false) && serbianRoot,
                            signedAt: signedAt, timeSource: source,
                            integrity: integrity, trust: trust, coverage: coverage,
                            reason: field(dict, "Reason"))
    }

    /// Chain to a Serbian qualified issuer (or a system root). Checks revocation online when possible.
    /// A certificate that has expired since is accepted when it was valid at the signing time.
    static func evaluate(leaf: SecCertificate, others: [SecCertificate], roots: [SecCertificate],
                         signedAt: Date?) -> (PDFSignature.Trust, serbianRoot: Bool) {
        let policies = [SecPolicyCreateBasicX509(), SecPolicyCreateRevocation(kSecRevocationUseAnyAvailableMethod)]
        var trustRef: SecTrust?
        guard SecTrustCreateWithCertificates(([leaf] + others) as CFArray, policies as CFArray, &trustRef) == errSecSuccess,
              let trust = trustRef else { return (.invalid, false) }
        SecTrustSetAnchorCertificates(trust, roots as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, false)
        SecTrustSetNetworkFetchAllowed(trust, true)

        func run() -> (ok: Bool, code: Int) {
            var err: CFError?
            let ok = SecTrustEvaluateWithError(trust, &err)
            return (ok, err.map { CFErrorGetCode($0) } ?? 0)
        }
        func anchoredInSerbia() -> Bool {
            guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let top = chain.last else { return false }
            let topData = SecCertificateCopyData(top) as Data
            return roots.contains { SecCertificateCopyData($0) as Data == topData }
        }

        var r = run()
        if r.ok { return (.trusted, anchoredInSerbia()) }
        if r.code == Int(errSecCertificateRevoked) { return (.revoked, anchoredInSerbia()) }
        if r.code == Int(errSecCertificateExpired), let signedAt {
            SecTrustSetVerifyDate(trust, signedAt as CFDate)
            r = run()
            if r.ok { return (.trustedAtSigningTime, anchoredInSerbia()) }
        }
        let unknown = [errSecNotTrusted, errSecCreateChainFailed, errSecMissingRequiredExtension].map(Int.init)
        return (unknown.contains(r.code) ? .unknownIssuer : .invalid, false)
    }
}
