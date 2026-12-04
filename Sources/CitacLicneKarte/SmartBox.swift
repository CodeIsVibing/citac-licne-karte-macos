import AppKit
import CryptoKit
import Foundation
import Network

// ePorezi without the SmartBox app. The ePorezi page talks to a local "SmartBox" over
// ws://127.0.0.1 (ports 17165, 20806, 65097): it asks for the reader, sends the PIN and an XML
// document, and expects it back signed (XML-DSig, enveloped, C14N, RSA-SHA256) with the
// qualified certificate. Protocol as implemented by Baš Čelik (internal/smartbox, MIT).

// MARK: - XML signature

enum XMLDSig {
    static let ns = "http://www.w3.org/2000/09/xmldsig#"

    /// Signs `xml` with an enveloped signature on the root element. `rawSign` gets the PKCS#1 block
    /// for the canonical SignedInfo (the card does raw RSA).
    static func sign(_ xml: Data, certificate der: Data,
                     rawSign: ([UInt8]) async throws -> [UInt8]) async throws -> Data {
        guard let text = String(data: xml, encoding: .utf8) else { throw AppError("Dokument nije u UTF-8 obliku.") }
        let doc = try XMLDocument(data: xml, options: [.nodePreserveWhitespace])
        guard let root = doc.rootElement(), let rootName = root.name else { throw AppError("Dokument nema korenski element.") }
        guard root.elements(forLocalName: "Signature", uri: ns).isEmpty else { throw AppError("Dokument je već potpisan.") }

        // Reference URI="" with the enveloped-signature transform: the whole document as it is now
        let digest = Data(SHA256.hash(data: Data(doc.canonicalXMLStringPreservingComments(false).utf8))).base64EncodedString()

        let signedInfo = signedInfoXML(digest: digest)
        // Inclusive C14N of SignedInfo: it inherits the dsig default namespace from Signature
        // and every prefixed namespace declared on the root.
        let prefixed = (root.namespaces ?? []).compactMap { n -> (String, String)? in
            guard let p = n.name, !p.isEmpty, p != "xml", let uri = n.stringValue else { return nil }
            return (p, uri)
        }.sorted { $0.0 < $1.0 }
        let nsAttrs = " xmlns=\"\(ns)\"" + prefixed.map { " xmlns:\($0.0)=\"\(escapeAttr($0.1))\"" }.joined()
        let canonical = signedInfo.replacingOccurrences(of: "<SignedInfo>", with: "<SignedInfo\(nsAttrs)>")

        guard let cert = SecCertificateCreateWithData(nil, der as CFData), let key = SecCertificateCopyKey(cert),
              let bits = (SecKeyCopyAttributes(key) as? [String: Any])?[kSecAttrKeySizeInBits as String] as? Int,
              let block = CMSBuilder.pkcs1Block([UInt8](canonical.utf8), keyBytes: bits / 8) else {
            throw AppError("Sertifikat sa kartice nije RSA.")
        }
        let signature = try await rawSign(block)
        guard SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data(canonical.utf8) as CFData, Data(signature) as CFData, nil) else {
            throw AppError("Potpis sa kartice ne odgovara sertifikatu.")
        }

        let fields = DER.certificateNames([UInt8](der))
        let keyInfo = "<KeyInfo><X509Data>"
            + "<X509Certificate>\(der.base64EncodedString())</X509Certificate>"
            + "<X509IssuerSerial><X509IssuerName>\(escapeText(fields.map { DN.rfc2253($0.issuer) } ?? ""))</X509IssuerName>"
            + "<X509SerialNumber>\(fields.map { DN.decimal($0.serial) } ?? "")</X509SerialNumber></X509IssuerSerial>"
            + "<X509SubjectName>\(escapeText(fields.map { DN.smartBoxSubject($0.subject) } ?? ""))</X509SubjectName>"
            + "</X509Data></KeyInfo>"
        let element = "<Signature xmlns=\"\(ns)\">\(signedInfo)<SignatureValue>\(Data(signature).base64EncodedString())</SignatureValue>\(keyInfo)</Signature>"

        // Insert before the root's closing tag, so the rest of the document stays byte for byte the same
        guard let close = text.range(of: "</\(rootName)>", options: .backwards) else { throw AppError("Korenski element nema zatvarajuću oznaku.") }
        var out = text
        out.insert(contentsOf: element, at: close.lowerBound)
        return Data(out.utf8)
    }

    /// Already canonical: no whitespace, end tags for empty elements, one attribute each.
    static func signedInfoXML(digest: String) -> String {
        "<SignedInfo>"
            + "<CanonicalizationMethod Algorithm=\"http://www.w3.org/TR/2001/REC-xml-c14n-20010315\"></CanonicalizationMethod>"
            + "<SignatureMethod Algorithm=\"http://www.w3.org/2001/04/xmldsig-more#rsa-sha256\"></SignatureMethod>"
            + "<Reference URI=\"\"><Transforms><Transform Algorithm=\"http://www.w3.org/2000/09/xmldsig#enveloped-signature\"></Transform></Transforms>"
            + "<DigestMethod Algorithm=\"http://www.w3.org/2001/04/xmlenc#sha256\"></DigestMethod>"
            + "<DigestValue>\(digest)</DigestValue></Reference>"
            + "</SignedInfo>"
    }

    static func escapeText(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    static func escapeAttr(_ s: String) -> String {
        escapeText(s).replacingOccurrences(of: "\"", with: "&quot;")
    }
}

extension DER {
    /// Serial number INTEGER, issuer Name and subject Name of a certificate (raw DER).
    static func certificateNames(_ cert: [UInt8]) -> (serial: [UInt8], issuer: [UInt8], subject: [UInt8])? {
        guard let c = element(cert, 0), let tbs = element(cert, c.header) else { return nil }
        var i = c.header + tbs.header
        if let v = element(cert, i), v.tag == 0xA0 { i += v.total }
        guard let serial = element(cert, i), serial.tag == 0x02 else { return nil }
        let serialBytes = Array(cert[i + serial.header..<i + serial.total]); i += serial.total
        guard let alg = element(cert, i) else { return nil }; i += alg.total
        guard let issuer = element(cert, i), issuer.tag == 0x30 else { return nil }
        let issuerBytes = Array(cert[i..<i + issuer.total]); i += issuer.total
        guard let validity = element(cert, i) else { return nil }; i += validity.total
        guard let subject = element(cert, i), subject.tag == 0x30 else { return nil }
        return (serialBytes, issuerBytes, Array(cert[i..<i + subject.total]))
    }
}

/// Distinguished names in the forms the SmartBox signature uses.
enum DN {
    typealias Attribute = (oid: String, value: String?, raw: [UInt8])

    /// RDNs of a Name, in DER order.
    static func attributes(_ name: [UInt8]) -> [[Attribute]] {
        guard let n = DER.element(name, 0) else { return [] }
        var out: [[Attribute]] = [], i = n.header
        while i < n.total, let set = DER.element(name, i) {
            var rdn: [Attribute] = [], j = i + set.header
            while j < i + set.total, let atv = DER.element(name, j) {
                let k = j + atv.header
                if let o = DER.element(name, k), o.tag == 0x06, let v = DER.element(name, k + o.total) {
                    let oid = oidString(Array(name[k + o.header..<k + o.total]))
                    let body = Array(name[k + o.total + v.header..<k + o.total + v.total])
                    let str: String? = switch v.tag {
                    case 0x0C, 0x13, 0x16, 0x14: String(bytes: body, encoding: v.tag == 0x0C ? .utf8 : .isoLatin1)
                    case 0x1E: String(bytes: body, encoding: .utf16BigEndian)
                    default: nil
                    }
                    rdn.append((oid, str, Array(name[k + o.total..<k + o.total + v.total])))
                }
                j += atv.total
            }
            out.append(rdn)
            i += set.total
        }
        return out
    }

    static func oidString(_ b: [UInt8]) -> String {
        guard let first = b.first else { return "" }
        var parts = [Int(first) / 40, Int(first) % 40], v = 0
        for x in b.dropFirst() {
            v = v << 7 | Int(x & 0x7F)
            if x & 0x80 == 0 { parts.append(v); v = 0 }
        }
        return parts.map(String.init).joined(separator: ".")
    }

    static let short = ["2.5.4.6": "C", "2.5.4.10": "O", "2.5.4.11": "OU", "2.5.4.3": "CN", "2.5.4.5": "SERIALNUMBER",
                        "2.5.4.7": "L", "2.5.4.8": "ST", "2.5.4.9": "STREET", "2.5.4.17": "POSTALCODE"]

    /// Same text as Go's pkix.Name.String(): RFC 2253 order (last RDN first), unknown types as OID=#hex.
    static func rfc2253(_ name: [UInt8]) -> String {
        attributes(name).reversed().map { rdn in
            rdn.map { a in
                if let label = short[a.oid], let v = a.value { return "\(label)=\(escape(v))" }
                return "\(a.oid)=#" + a.raw.map { String(format: "%02x", $0) }.joined()
            }.joined(separator: "+")
        }.joined(separator: ",")
    }

    static func escape(_ v: String) -> String {
        var out = ""
        for (i, ch) in v.enumerated() {
            if ",+\"\\<>;".contains(ch) || (i == 0 && (ch == " " || ch == "#")) || (i == v.count - 1 && ch == " ") { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// "CN=…, GIVENNAME=…, SURNAME=…, SERIALNUMBER=…, SERIALNUMBER=…, C=…", the PNORS serial first.
    static func smartBoxSubject(_ name: [UInt8]) -> String {
        let all = attributes(name).flatMap { $0 }
        let value = { (oid: String) in all.first { $0.oid == oid }?.value ?? "" }
        var serials = all.filter { $0.oid == "2.5.4.5" }.compactMap(\.value)
        while serials.count < 2 { serials.append("") }
        if serials[1].contains("PNORS") { serials.swapAt(0, 1) }
        return "CN=\(value("2.5.4.3")), GIVENNAME=\(value("2.5.4.42")), SURNAME=\(value("2.5.4.4")), SERIALNUMBER=\(serials[0]), SERIALNUMBER=\(serials[1]), C=\(value("2.5.4.6"))"
    }

    /// Unsigned big-endian integer as decimal text.
    static func decimal(_ bytes: [UInt8]) -> String {
        var digits = [UInt8](repeating: 0, count: 1)
        for byte in bytes {
            var carry = Int(byte)
            for k in 0..<digits.count {
                let v = Int(digits[k]) * 256 + carry
                digits[k] = UInt8(v % 10); carry = v / 10
            }
            while carry > 0 { digits.append(UInt8(carry % 10)); carry /= 10 }
        }
        while digits.count > 1, digits.last == 0 { digits.removeLast() }
        return digits.reversed().map(String.init).joined()
    }
}

// MARK: - Local SmartBox server

/// Listens on 127.0.0.1 only and accepts connections only from the ePorezi pages.
@MainActor
final class SmartBox: ObservableObject {
    static let shared = SmartBox()
    static let enabledKey = "smartBox"
    static let ports: [UInt16] = [17165, 20806, 65097]
    static let origins = ["https://eporezi.purs.gov.rs", "https://test.purs.gov.rs"]

    @Published private(set) var port: UInt16?
    @Published var lastEvent: String?
    private var listener: NWListener?
    private var monitor: CardMonitor?
    private let queue = DispatchQueue(label: "rs.codeisvibing.citac-licne-karte.smartbox")

    func start(monitor: CardMonitor) {
        self.monitor = monitor
        guard listener == nil, UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true else { return }
        for p in Self.ports {
            let ws = NWProtocolWebSocket.Options()
            ws.autoReplyPing = true
            ws.setClientRequestHandler(queue) { _, headers in
                let origin = headers.first { $0.name.lowercased() == "origin" }?.value ?? ""
                return NWProtocolWebSocket.Response(status: Self.origins.contains(origin) ? .accept : .reject, subprotocol: nil)
            }
            let params = NWParameters.tcp
            params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: p)!)
            params.allowLocalEndpointReuse = true
            guard let l = try? NWListener(using: params) else { continue }
            l.newConnectionHandler = { [weak self] c in Task { @MainActor in self?.accept(c) } }
            l.start(queue: queue)
            listener = l
            port = p
            return
        }
    }

    func stop() { listener?.cancel(); listener = nil; port = nil }

    // Per page session (sbSession): the chosen certificate
    private var sessions: [String: String] = [:]

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] st in
            if case .ready = st { Task { @MainActor in self?.send(c, "ON_OPEN_EVENT", [
                "appName": "SmartBox", "appVersion": "2.0.0", "appBuild": 1,
                "osName": "darwin", "osVersion": ProcessInfo.processInfo.operatingSystemVersionString, "osArch": "arm64"]) } }
        }
        c.start(queue: queue)
        receive(c, session: "")
    }

    private func receive(_ c: NWConnection, session: String) {
        c.receiveMessage { [weak self] data, _, _, error in
            guard error == nil, let data else { c.cancel(); return }
            Task { @MainActor in
                guard let self else { return }
                var sid = session
                do { try await self.handle(data, c, &sid) } catch {
                    if case CardError.pinWrong(let n) = error { self.monitor?.pinTries = n }
                    if case CardError.pinBlocked = error { self.monitor?.pinTries = 0 }
                    self.lastEvent = "ePorezi: " + error.localizedDescription
                    self.send(c, "ERROR", ["message": error.localizedDescription], status: 1)
                }
                self.receive(c, session: sid)
            }
        }
    }

    private func send(_ c: NWConnection, _ op: String, _ payload: Any, status: Int = 0) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["operation": op, "status": status, "payload": payload]) else { return }
        let ctx = NWConnection.ContentContext(identifier: "smartbox", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
        c.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    /// The ePorezi page sends the PIN typed on the page. Left empty there, the PIN is asked here,
    /// in the app's own window, and never passes through the web page.
    private func localPIN(_ fromPage: String?, purpose: String) throws -> String {
        let page = (fromPage ?? "").trimmingCharacters(in: .whitespaces)
        if !page.isEmpty { return page }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = t("PIN lične karte")
        a.informativeText = t("Unesite PIN za \(purpose). PIN ostaje na ovom Mac-u i ide samo do kartice.")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        a.accessoryView = field
        a.addButton(withTitle: t("U redu"))
        a.addButton(withTitle: t("Otkaži"))
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else {
            throw AppError("PIN nije unet.")
        }
        return field.stringValue
    }

    private func handle(_ data: Data, _ c: NWConnection, _ sid: inout String) async throws {
        guard let msg = try JSONSerialization.jsonObject(with: data) as? [String: Any], let op = msg["operation"] as? String else {
            throw AppError("Neispravan zahtev ePorezi stranice.")
        }
        let input = (msg["input"] ?? msg["Input"]) as? [String: Any] ?? [:]
        guard let monitor else { throw AppError("Čitač nije spreman.") }
        switch op {
        case "GET_INFO":
            sid = input["sbSession"] as? String ?? ""
            send(c, op, ["terminalId": 0, "providerId": 3, "certificateId": sessions[sid] ?? ""])
        case "GET_PROVIDERS":
            send(c, op, ["providers": [["id": 3, "name": "Ministarstvo unutrašnjih poslova CA"]]])
        case "GET_TERMINALS":
            send(c, op, ["terminals": monitor.readerName.isEmpty ? [] : [["id": "0", "name": monitor.readerName]]])
        case "GET_CERTIFICATES":
            let pin = try localPIN(input["pin"] as? String, purpose: "prijavu na ePorezi")
            let signing = try await monitor.withCard { reader -> [[String: String]] in
                try await reader.verifyPIN(pin)
                return try await reader.identities().filter { $0.cert.nonRepudiation == true && $0.keyFile != nil }
                    .map { ["alias": $0.keyFile!.map { String(format: "%02x", $0) }.joined(), "name": $0.cert.subject] }
            }
            monitor.pinTries = 3
            lastEvent = "ePorezi: PIN prihvaćen."
            send(c, op, ["certificates": signing])
        case "GET_SIGNED_XML":
            let pin = try localPIN(input["pin"] as? String, purpose: "potpis dokumenta na ePorezima")
            let alias = (input["certificate"] as? [String: Any])?["alias"] as? String ?? ""
            let b64 = (input["xml"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "="))
            guard let xml = Data(base64Encoded: b64 + String(repeating: "=", count: (4 - b64.count % 4) % 4)) else {
                throw AppError("Dokument za potpis nije ispravan.")
            }
            let ids = try await monitor.withCard { try await $0.identities() }
            guard let id = ids.first(where: { $0.keyFile?.map { String(format: "%02x", $0) }.joined() == alias }), let keyFile = id.keyFile else {
                throw AppError("Sertifikat za potpis nije na kartici u čitaču.")
            }
            sessions[sid] = alias
            let signed = try await XMLDSig.sign(xml, certificate: id.cert.der) { block in
                try await monitor.withCard { try await $0.signRaw(block, keyFile: keyFile, pin: pin) }
            }
            monitor.pinTries = 3
            lastEvent = "ePorezi: dokument potpisan."
            send(c, op, ["xml": signed.base64EncodedString()])
        default:
            throw AppError("Nepoznat zahtev: \(op)")
        }
    }
}
