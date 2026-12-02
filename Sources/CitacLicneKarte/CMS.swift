import CryptoKit
import Foundation
import Security

/// Just enough DER to build a CAdES-BES / PAdES-baseline SignedData (RSA, SHA-256).
enum DER {
    static func tlv(_ tag: UInt8, _ body: [UInt8]) -> [UInt8] {
        let n = body.count
        let len: [UInt8] = n < 0x80 ? [UInt8(n)]
            : n < 0x100 ? [0x81, UInt8(n)]
            : n < 0x10000 ? [0x82, UInt8(n >> 8), UInt8(n & 0xFF)]
            : [0x83, UInt8(n >> 16), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)]
        return [tag] + len + body
    }
    static func seq(_ parts: [UInt8]...) -> [UInt8] { tlv(0x30, parts.flatMap { $0 }) }
    static func set(_ parts: [[UInt8]]) -> [UInt8] {
        // DER SET OF: elements sorted by their encoding
        tlv(0x31, parts.sorted { $0.lexicographicallyPrecedes($1) }.flatMap { $0 })
    }
    static func int(_ v: Int) -> [UInt8] { tlv(0x02, [UInt8(v)]) }
    static func octets(_ d: [UInt8]) -> [UInt8] { tlv(0x04, d) }
    static let null: [UInt8] = [0x05, 0x00]

    static func oid(_ s: String) -> [UInt8] {
        let p = s.split(separator: ".").compactMap { Int($0) }
        var body: [UInt8] = [UInt8(p[0] * 40 + p[1])]
        for v in p.dropFirst(2) {
            var chunk: [UInt8] = [UInt8(v & 0x7F)], x = v >> 7
            while x > 0 { chunk.insert(UInt8(x & 0x7F) | 0x80, at: 0); x >>= 7 }
            body += chunk
        }
        return tlv(0x06, body)
    }

    /// Splits a DER element into (tag, header length, total length) at offset i.
    static func element(_ d: [UInt8], _ i: Int) -> (tag: UInt8, header: Int, total: Int)? {
        guard i + 1 < d.count else { return nil }
        let first = d[i + 1]
        if first < 0x80 { return (d[i], 2, 2 + Int(first)) }
        let n = Int(first & 0x7F)
        guard n >= 1, n <= 3, i + 1 + n < d.count else { return nil }
        var len = 0
        for k in 0..<n { len = len << 8 | Int(d[i + 2 + k]) }
        return (d[i], 2 + n, 2 + n + len)
    }

    /// Raw issuer Name and serialNumber INTEGER of a certificate (for IssuerAndSerialNumber).
    static func issuerAndSerial(_ cert: [UInt8]) -> (issuer: [UInt8], serial: [UInt8])? {
        guard let c = element(cert, 0), let tbs = element(cert, c.header) else { return nil }
        var i = c.header + tbs.header
        if let v = element(cert, i), v.tag == 0xA0 { i += v.total }            // [0] version
        guard let serial = element(cert, i), serial.tag == 0x02 else { return nil }
        let serialBytes = Array(cert[i..<i + serial.total]); i += serial.total
        guard let alg = element(cert, i) else { return nil }; i += alg.total   // signature algorithm
        guard let issuer = element(cert, i), issuer.tag == 0x30 else { return nil }
        return (Array(cert[i..<i + issuer.total]), serialBytes)
    }
}

enum CMSBuilder {
    static let sha256 = DER.seq(DER.oid("2.16.840.1.101.3.4.2.1"))
    static let idData = DER.oid("1.2.840.113549.1.7.1")

    /// Signed attributes for a PAdES baseline signature: content type, message digest and
    /// signing-certificate-v2. Signing time goes in the PDF (/M), as PAdES asks.
    static func signedAttributes(contentDigest: [UInt8], signerCert: [UInt8]) -> [[UInt8]] {
        let certHash = [UInt8](SHA256.hash(data: signerCert))
        return [
            DER.seq(DER.oid("1.2.840.113549.1.9.3"), DER.set([idData])),
            DER.seq(DER.oid("1.2.840.113549.1.9.4"), DER.set([DER.octets(contentDigest)])),
            DER.seq(DER.oid("1.2.840.113549.1.9.16.2.47"), DER.set([DER.seq(DER.seq(DER.seq(DER.octets(certHash))))])),
        ]
    }

    /// What the card signs: the DER SET of the signed attributes.
    static func toBeSigned(_ attrs: [[UInt8]]) -> [UInt8] { DER.set(attrs) }

    /// EMSA-PKCS1-v1_5 block for SHA-256, sized to the RSA modulus: the card does raw RSA.
    static func pkcs1Block(_ message: [UInt8], keyBytes: Int) -> [UInt8]? {
        let digestInfo: [UInt8] = [0x30, 0x31, 0x30, 0x0D, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20]
            + [UInt8](SHA256.hash(data: message))
        guard keyBytes >= digestInfo.count + 11 else { return nil }
        return [0x00, 0x01] + [UInt8](repeating: 0xFF, count: keyBytes - digestInfo.count - 3) + [0x00] + digestInfo
    }

    static func signedData(attrs: [[UInt8]], signature: [UInt8], signerCert: [UInt8], chain: [[UInt8]],
                           unsigned: [[UInt8]] = []) -> [UInt8]? {
        guard let (issuer, serial) = DER.issuerAndSerial(signerCert) else { return nil }
        // signedAttrs is [0] IMPLICIT: same bytes as the SET, with tag A0
        var implicitAttrs = DER.set(attrs); implicitAttrs[0] = 0xA0
        // unsignedAttrs (the signature timestamp) is [1] IMPLICIT
        var implicitUnsigned = DER.set(unsigned); implicitUnsigned[0] = 0xA1
        let signerInfo = DER.seq(
            DER.int(1),
            DER.seq(issuer, serial),
            sha256,
            implicitAttrs,
            DER.seq(DER.oid("1.2.840.113549.1.1.1"), DER.null),
            DER.tlv(0x04, signature),
            unsigned.isEmpty ? [] : implicitUnsigned
        )
        let certs = DER.tlv(0xA0, ([signerCert] + chain).flatMap { $0 })
        let sd = DER.seq(DER.int(1), DER.set([sha256]), DER.seq(idData), certs, DER.set([signerInfo]))
        return DER.seq(DER.oid("1.2.840.113549.1.7.2"), DER.tlv(0xA0, sd))
    }

    /// Intermediate certificates (from TrustAnchors) that issued `cert`, so verifiers need no download.
    static func chain(for cert: SecCertificate) -> [[UInt8]] {
        let issuer = SecCertificateCopyNormalizedIssuerSequence(cert) as Data?
        return TrustAnchors.intermediates.compactMap(PDFSignatureCheck.cert).filter {
            (SecCertificateCopyNormalizedSubjectSequence($0) as Data?) == issuer
        }.map { [UInt8](SecCertificateCopyData($0) as Data) }
    }
}

/// RFC 3161 timestamp of the signature value (PAdES-T): proof of when the document was signed,
/// independent of the signer's clock. Only a SHA-256 hash leaves the Mac.
enum Timestamp {
    static let authorities = ["http://timestamp.digicert.com", "https://freetsa.org/tsr"]

    static func token(for signature: [UInt8]) async throws -> [UInt8] {
        var nonce = (0..<8).map { _ in UInt8.random(in: 0...255) }
        nonce[0] = nonce[0] & 0x7F | 0x01   // positive, no leading zero
        let request = DER.seq(
            DER.int(1),
            DER.seq(DER.seq(DER.oid("2.16.840.1.101.3.4.2.1"), DER.null), DER.octets([UInt8](SHA256.hash(data: signature)))),
            DER.tlv(0x02, nonce),
            DER.tlv(0x01, [0xFF])   // certReq: include the TSA certificate
        )
        var lastError: Error = PDFError.unsupported("vremenski žig")
        for url in authorities {
            do {
                var req = URLRequest(url: URL(string: url)!, timeoutInterval: 12)
                req.httpMethod = "POST"
                req.setValue("application/timestamp-query", forHTTPHeaderField: "Content-Type")
                req.httpBody = Data(request)
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw PDFError.unsupported("vremenski žig") }
                return try parse([UInt8](data))
            } catch { lastError = error }
        }
        throw lastError
    }

    /// TimeStampResp: SEQUENCE { status PKIStatusInfo, timeStampToken ContentInfo }; status 0 or 1 is granted.
    static func parse(_ r: [UInt8]) throws -> [UInt8] {
        guard let outer = DER.element(r, 0), outer.tag == 0x30,
              let status = DER.element(r, outer.header), status.tag == 0x30,
              let code = DER.element(r, outer.header + status.header), code.tag == 0x02,
              let value = r[safe: outer.header + status.header + code.header], value <= 1 else {
            throw PDFError.unsupported("vremenski žig nije odobren")
        }
        let at = outer.header + status.total
        guard let token = DER.element(r, at), token.tag == 0x30, at + token.total <= r.count else {
            throw PDFError.unsupported("vremenski žig")
        }
        return Array(r[at..<at + token.total])
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Signs a PDF: placeholder, hash of the byte range, signature from `rawSign` (raw RSA on a
/// PKCS#1 block, done by the ID card), CMS into the placeholder, then a check of the result.
enum PDFSigner {
    struct Signed { let pdf: Data; let check: PDFSignature?; var timestamped = false }

    /// `timestamp`: ask a timestamp authority for proof of the signing time; without internet the
    /// document is signed anyway, only without the timestamp (`timestamped` is false).
    static func sign(_ original: Data, certificate der: Data, name: String, reason: String?, location: String?,
                     stamp: [String]? = nil, timestamp: Bool = false, extraAnchors: [SecCertificate] = [],
                     rawSign: ([UInt8]) async throws -> [UInt8]) async throws -> Signed {
        guard let cert = SecCertificateCreateWithData(nil, der as CFData), let key = SecCertificateCopyKey(cert),
              let attrs = SecKeyCopyAttributes(key) as? [String: Any],
              (attrs[kSecAttrKeyType as String] as? String) == (kSecAttrKeyTypeRSA as String),
              let bits = attrs[kSecAttrKeySizeInBits as String] as? Int else {
            throw PDFError.unsupported("sertifikat sa kartice nije RSA")
        }
        let placeholder = try PDFSignaturePlaceholder.prepare(original, name: name, reason: reason, location: location, stamp: stamp)
        let digest = [UInt8](SHA256.hash(data: placeholder.signedData))
        let signedAttrs = CMSBuilder.signedAttributes(contentDigest: digest, signerCert: [UInt8](der))
        let tbs = CMSBuilder.toBeSigned(signedAttrs)
        guard let block = CMSBuilder.pkcs1Block(tbs, keyBytes: bits / 8) else { throw PDFError.unsupported("ključ") }
        let signature = try await rawSign(block)
        // The card must have signed with the key of this certificate.
        guard SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data(tbs) as CFData, Data(signature) as CFData, nil) else {
            throw PDFError.unsupported("potpis sa kartice ne odgovara sertifikatu")
        }
        var unsigned: [[UInt8]] = []
        if timestamp, let token = try? await Timestamp.token(for: signature) {
            unsigned = [DER.seq(DER.oid("1.2.840.113549.1.9.16.2.14"), DER.set([token]))]
        }
        guard let cms = CMSBuilder.signedData(attrs: signedAttrs, signature: signature, signerCert: [UInt8](der),
                                              chain: CMSBuilder.chain(for: cert), unsigned: unsigned) else { throw PDFError.malformed("CMS") }
        let pdf = try placeholder.filled(with: Data(cms))
        let check = PDFSignatureCheck.check(pdf, extraAnchors: extraAnchors).last
        guard check?.integrity == .intact, check?.coverage == .wholeDocument else {
            throw PDFError.unsupported("provera potpisanog fajla nije prošla")
        }
        return Signed(pdf: pdf, check: check, timestamped: !unsigned.isEmpty)
    }
}
