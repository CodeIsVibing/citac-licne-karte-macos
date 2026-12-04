// CryptoTokenKit driver for Serbian eID cards (Gemalto / CardEdge PKCS#15 applet).
// Makes the ID card certificates usable in Safari, Chrome, Brave and other apps
// that use the macOS keychain. Card layout and APDUs follow srb-id-pkcs11
// (github.com/ubavic/srb-id-pkcs11, public domain).
import CryptoTokenKit
import Foundation
import os

private let log = Logger(subsystem: "rs.codeisvibing.citac-licne-karte.token", category: "token")
private let pkcs15AID = Data([0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35])

enum CardEdge {
    static func ok(_ sw: UInt16) -> Bool { sw == 0x9000 }

    static func selectApp(_ card: TKSmartCard) throws {
        let (sw, _) = try card.send(ins: 0xA4, p1: 0x04, p2: 0x00, data: pkcs15AID, le: nil)
        guard ok(sw) else { throw TKError(.objectNotFound) }
    }

    /// Selects an elementary file and returns its size from the FCI.
    static func select(_ card: TKSmartCard, _ name: [UInt8]) throws -> Int {
        let (sw, rsp) = try card.send(ins: 0xA4, p1: 0x00, p2: 0x00, data: Data(name), le: 0xFF)
        guard ok(sw), rsp.count >= 4 else { throw TKError(.objectNotFound) }
        return Int(rsp[rsp.startIndex + 2]) << 8 | Int(rsp[rsp.startIndex + 3])
    }

    static func readFile(_ card: TKSmartCard, _ name: [UInt8]) throws -> [UInt8] {
        var left = try select(card, name), off = 0, out: [UInt8] = []
        while left > 0 {
            let (sw, rsp) = try card.send(ins: 0xB0, p1: UInt8(off >> 8), p2: UInt8(off & 0xFF), data: nil, le: min(left, 0xFF))
            guard ok(sw), !rsp.isEmpty else { break }
            out += rsp; off += rsp.count; left -= rsp.count
        }
        return out
    }

    /// Exclusive card session with a time limit. Right after insertion the reading app and the
    /// system may hold the card; waiting without a limit kept the card blocked for minutes
    /// (nothing else could read it). If the session is granted after the limit, it is closed at once.
    static func inSession<T>(_ card: TKSmartCard, timeout: TimeInterval, _ body: () throws -> T) throws -> T {
        let sem = DispatchSemaphore(value: 0), lock = NSLock()
        var began = false, abandoned = false, failure: Error?
        card.beginSession { ok, err in
            lock.lock(); defer { lock.unlock() }
            if abandoned { if ok { card.endSession() }; return }
            began = ok; failure = err; sem.signal()
        }
        if sem.wait(timeout: .now() + timeout) == .timedOut {
            lock.lock(); abandoned = !began; let b = began; lock.unlock()
            if !b {
                log.error("card session not granted within \(timeout, privacy: .public) s")
                throw TKError(.communicationError)
            }
        }
        guard began else { throw failure ?? TKError(.communicationError) }
        defer { card.endSession() }
        return try body()
    }

    struct Identity {
        let certificate: SecCertificate
        let certFile: [UInt8]
        let keyFile: [UInt8]
        let label: String
    }

    /// Reads the PKCS#15 index (8FFF), pairs certificates with private keys by their 20-byte id.
    static func identities(_ card: TKSmartCard) throws -> [Identity] {
        try selectApp(card)
        let index = try readFile(card, [0x8F, 0xFF])
        guard index.count >= 2 else { return [] }
        let count = min(Int(index[0]) | Int(index[1]) << 8, (index.count - 2) / 2)
        var certs: [(id: [UInt8], file: [UInt8], label: String, der: Data)] = []
        var keys: [[UInt8]: [UInt8]] = [:]  // meta id -> private key file

        for i in 0..<count {
            let p = 2 + 2 * i
            guard let meta = try? readFile(card, [index[p + 1], index[p]]), meta.count >= 4 else { continue }
            let cls = meta[0], file = [meta[1], meta[2]]
            var pos = 3
            let labelLen = Int(meta[pos]); pos += 1
            let label = String(decoding: meta[pos..<min(pos + labelLen, meta.count)], as: UTF8.self)
            pos += labelLen
            guard pos < meta.count, meta[pos] == 20, pos + 21 <= meta.count else { continue }
            let id = Array(meta[pos + 1..<pos + 21])

            switch cls {
            case 0x01:  // certificate: 6-byte header, then zlib
                guard let raw = try? readFile(card, file), raw.count > 8,
                      let der = try? (Data(raw[8...]) as NSData).decompressed(using: .zlib) as Data else { continue }
                certs.append((id, file, label, der))
            case 0x02:  // public key file names its private key at bytes 3..4
                guard let pub = try? readFile(card, file), pub.count >= 5, pub[0] == 0x00, pub[1] == 0x05 else { continue }
                keys[id] = [pub[3], pub[4]]
            default: break
            }
        }

        let all: [Identity] = certs.compactMap { c in
            guard let key = keys[c.id], let cert = SecCertificateCreateWithData(nil, c.der as CFData) else { return nil }
            let summary = SecCertificateCopySubjectSummary(cert) as String? ?? c.label
            return Identity(certificate: cert, certFile: c.file, keyFile: key, label: summary)
        }
        // Cards with two certificates carry one for login and one for qualified signing
        // (non-repudiation). Browsers then ask which one to use, and only the login one works.
        // Publish only the login certificate; never drop all of them.
        if publishSigning { return all }
        let login = all.filter { !isSigningOnly($0.certificate) }
        return login.isEmpty ? all : login
    }

    /// Set by the app ("Kvalifikovani sertifikat i u drugim programima"): publish the qualified signing
    /// certificate as well, for Acrobat and other programs. The sandbox allows reading only this folder;
    /// NSHomeDirectory() is the container here, so the real home comes from the password database.
    static var publishSigning: Bool {
        guard let pw = getpwuid(getuid()), let home = String(validatingUTF8: pw.pointee.pw_dir) else { return false }
        let url = URL(fileURLWithPath: home + "/Library/Application Support/Citac licne karte drajver/podesavanja.plist")
        let dict = (try? Data(contentsOf: url)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        return dict?["publishSigning"] as? Bool ?? false
    }

    static func isSigningOnly(_ cert: SecCertificate) -> Bool {
        guard let values = SecCertificateCopyValues(cert, [kSecOIDKeyUsage] as CFArray, nil) as? [String: Any],
              let usage = values[kSecOIDKeyUsage as String] as? [String: Any],
              let bits = (usage[kSecPropertyKeyValue as String] as? NSNumber)?.uint32Value else { return false }
        return bits & 0x2 != 0  // kSecKeyUsageNonRepudiation
    }
}

// MARK: - Driver

@objc(TokenDriver)
final class TokenDriver: TKSmartCardTokenDriver, TKSmartCardTokenDriverDelegate {
    override init() {
        super.init()
        delegate = self
    }

    func tokenDriver(_ driver: TKSmartCardTokenDriver, createTokenFor smartCard: TKSmartCard, aid: Data?) throws -> TKSmartCardToken {
        let atr = smartCard.slot.atr?.bytes.map { String(format: "%02X", $0) }.joined() ?? "?"
        log.notice("createToken for ATR \(atr, privacy: .public)")
        do {
            return try Token(smartCard: smartCard, aid: aid, driver: self)
        } catch {
            log.error("createToken failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }
}

// MARK: - Token

final class Token: TKSmartCardToken, TKTokenDelegate {
    init(smartCard: TKSmartCard, aid: Data?, driver: TKSmartCardTokenDriver) throws {
        log.notice("createToken: waiting for the card session")
        // The app reads the same card right after insertion (older cards take ~4 s plus the
        // certificate read); 8 s was too short and the card then had no token until reinserted.
        let ids = try CardEdge.inSession(smartCard, timeout: 25) {
            log.notice("createToken: session begun, reading certificates")
            return try CardEdge.identities(smartCard)
        }
        guard !ids.isEmpty else {
            log.error("no identities on card")
            throw TKError(.objectNotFound)
        }
        // Stable per card: serial number of the first certificate.
        let serial = (SecCertificateCopySerialNumberData(ids[0].certificate, nil) as Data?)?
            .map { String(format: "%02X", $0) }.joined() ?? UUID().uuidString
        super.init(smartCard: smartCard, aid: aid ?? pkcs15AID, instanceID: serial, tokenDriver: driver)
        delegate = self

        var items: [TKTokenKeychainItem] = []
        for id in ids {
            guard let cert = TKTokenKeychainCertificate(certificate: id.certificate, objectID: Data(id.certFile)),
                  let key = TKTokenKeychainKey(certificate: id.certificate, objectID: Data(id.keyFile)) else { continue }
            cert.label = id.label
            key.label = id.label
            key.canSign = true
            key.canDecrypt = false
            key.canPerformKeyExchange = false
            key.isSuitableForLogin = false
            key.constraints = [NSNumber(value: TKTokenOperation.signData.rawValue): "PIN" as NSString]
            items += [cert, key]
        }
        keychainContents?.fill(with: items)
        log.notice("token ready with \(ids.count) identities")
    }

    func createSession(_ token: TKToken) throws -> TKTokenSession {
        let s = TokenSession(token: token)
        s.delegate = s
        return s
    }
}

// MARK: - Session

final class TokenSession: TKSmartCardTokenSession, TKTokenSessionDelegate {
    func tokenSession(_ session: TKTokenSession, supports operation: TKTokenOperation,
                      keyObjectID: Any, algorithm: TKTokenKeyAlgorithm) -> Bool {
        // The card signs raw RSA blocks. macOS adds PKCS#1 v1.5 or PSS padding itself.
        operation == .signData && algorithm.isAlgorithm(.rsaSignatureRaw)
    }

    func tokenSession(_ session: TKTokenSession, beginAuthFor operation: TKTokenOperation,
                      constraint: Any) throws -> TKTokenAuthOperation {
        let op = PINAuth()
        op.pinFormat.charset = .numeric
        op.pinFormat.minPINLength = 4
        op.pinFormat.maxPINLength = 8
        op.smartCard = smartCard
        return op
    }

    func tokenSession(_ session: TKTokenSession, sign dataToSign: Data, keyObjectID: Any,
                      algorithm: TKTokenKeyAlgorithm) throws -> Data {
        guard let key = keyObjectID as? Data, key.count == 2, (128...256).contains(dataToSign.count) else {
            throw TKError(.badParameter)
        }
        let block = [UInt8](dataToSign)
        let smartCard = self.smartCard
        return try smartCard.withSession {
            // MSE SET: plain RSA (algorithm 0) with this private key
            let (mse, _) = try smartCard.send(ins: 0x22, p1: 0x41, p2: 0xB6,
                                              data: Data([0x80, 0x01, 0x00, 0x84, 0x02, key[key.startIndex], key[key.startIndex + 1]]), le: nil)
            // Not logged in, or another app (e.g. the ID reader) selected a different applet:
            // ask for the PIN again, PINAuth reselects the PKCS#15 applet first.
            guard CardEdge.ok(mse) else {
                log.notice("MSE \(String(format: "%04X", mse), privacy: .public), asking for PIN")
                throw TKError(.authenticationNeeded)
            }
            // PSO COMPUTE DIGITAL SIGNATURE: first byte of the block goes in P2, the rest in the body
            let (sw, sig) = try smartCard.send(ins: 0x2A, p1: 0x9E, p2: block[0], data: Data(block[1...]), le: 256)
            if sw == 0x6982 { throw TKError(.authenticationNeeded) }
            guard CardEdge.ok(sw), !sig.isEmpty else { log.error("PSO \(String(format: "%04X", sw), privacy: .public)"); throw TKError(.corruptedData) }
            return sig
        }
    }
}

// MARK: - PIN

/// Sends VERIFY itself, after selecting the PKCS#15 applet. Another app may have selected
/// the ID data applet in between, and VERIFY sent there still uses up a PIN try.
/// Never sends a PIN when the card has one try or none left: the last try stays with the user.
final class PINAuth: TKTokenSmartCardPINAuthOperation {
    override func finish() throws {
        guard let pin, let card = smartCard,
              (4...8).contains(pin.count), pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw TKError(.authenticationFailed)
        }
        try card.withSession {
            try CardEdge.selectApp(card)
            // VERIFY without data only reports the counter (63Cx), it never uses up a try.
            let (counter, _) = try card.send(ins: 0x20, p1: 0x00, p2: 0x80, data: nil, le: nil)
            if counter == 0x6983 || counter == 0x63C0 || counter == 0x63C1 {
                log.error("PIN not sent, tries left: \(String(format: "%04X", counter), privacy: .public)")
                throw TKError(.authenticationFailed)
            }
            let block = Array((Array(pin.utf8) + [UInt8](repeating: 0, count: 8)).prefix(8))
            let (sw, _) = try card.send(ins: 0x20, p1: 0x00, p2: 0x80, data: Data(block), le: nil)
            guard CardEdge.ok(sw) else {
                log.error("VERIFY \(String(format: "%04X", sw), privacy: .public)")
                throw TKError(.authenticationFailed)
            }
        }
    }
}
