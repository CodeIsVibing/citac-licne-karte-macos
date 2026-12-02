// Card protocol for Serbian eID and RFZO medical cards.
// Ported from Bas Celik (github.com/ubavic/bas-celik, MIT, (c) Nikola Ubavic).
import Foundation

// MARK: - Transport

protocol CardIO {
    var atr: [UInt8] { get }
    func transmit(_ apdu: [UInt8]) async throws -> [UInt8]
}

enum CardError: LocalizedError {
    case unknownCard(String)
    case io(String)
    case pinInvalid
    case pinWrong(triesLeft: Int)
    case pinBlocked
    case pinLastTry
    case notSupported

    var errorDescription: String? {
        switch self {
        case .unknownCard:
            return "Ova kartica nije prepoznata. Aplikacija čita ličnu kartu, zdravstvenu knjižicu i saobraćajnu dozvolu sa čipom."
        case .io(let what):
            return "Kartica nije pročitana do kraja (\(what)). Izvadite karticu i ubacite je ponovo."
        case .pinInvalid:
            return "PIN mora imati od 4 do 8 cifara."
        case .pinWrong(let n):
            return n == 1 ? "PIN nije tačan. Ostao je još 1 pokušaj pre zaključavanja kartice."
                          : "PIN nije tačan. Ostalo je još \(n) pokušaja pre zaključavanja kartice."
        case .pinBlocked:
            return "PIN je zaključan posle previše pogrešnih pokušaja. Za otključavanje je potreban PUK ili odlazak u MUP."
        case .pinLastTry:
            return "Na kartici je ostao samo jedan pokušaj za PIN. Aplikacija ga ne koristi, da se kartica ne bi zaključala greškom. Ako ste sigurni u PIN, promenite ga u „Promena PIN-a“: tačan unos vraća brojač na 3."
        case .notSupported:
            return "Ova kartica ne podržava ovu radnju."
        }
    }
}

// MARK: - APDU and TLV

enum APDU {
    /// Short APDU (ISO 7816-4). Data up to 255 bytes, Le up to 256 (0 = absent).
    static func build(_ cla: UInt8, _ ins: UInt8, _ p1: UInt8, _ p2: UInt8,
                      data: [UInt8] = [], le: Int = 0) -> [UInt8] {
        var a = [cla, ins, p1, p2]
        if !data.isEmpty { a.append(UInt8(data.count)); a += data }
        if le > 0 { a.append(le == 256 ? 0 : UInt8(le)) }
        return a
    }

    static func ok(_ rsp: [UInt8]) -> Bool { rsp.suffix(2) == [0x90, 0x00] }
}

enum TLV {
    /// Simple TLV: 2-byte little-endian tag, 2-byte little-endian length, value.
    static func parse(_ d: [UInt8]) throws -> [Int: [UInt8]] {
        var m: [Int: [UInt8]] = [:]
        var i = 0
        while i < d.count {
            guard i + 4 <= d.count else { throw CardError.io("TLV zaglavlje") }
            let tag = Int(d[i]) | Int(d[i + 1]) << 8
            let len = Int(d[i + 2]) | Int(d[i + 3]) << 8
            i += 4
            guard i + len <= d.count else { throw CardError.io("TLV dužina") }
            m[tag] = Array(d[i..<i + len])
            i += len
        }
        return m
    }

    static func string(_ m: [Int: [UInt8]], _ tag: Int) -> String {
        guard let v = m[tag] else { return "" }
        return String(decoding: v, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Medical cards store text as UTF-16LE, usually with a BOM.
    static func utf16(_ m: [Int: [UInt8]], _ tag: Int) -> String {
        guard var v = m[tag], !v.isEmpty else { return "" }
        if v.starts(with: [0xFF, 0xFE]) { v.removeFirst(2) }
        return (String(data: Data(v), encoding: .utf16LittleEndian) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
    }

    static func bool(_ m: [Int: [UInt8]], _ tag: Int) -> Bool { m[tag] == [0x31] }
}

/// DDMMYYYY to DD.MM.YYYY.
func formatCardDate(_ s: String) -> String {
    let c = Array(s)
    guard c.count == 8 else { return s }
    if c[4] == "0" { return "Nije dostupan" }
    return "\(String(c[0...1])).\(String(c[2...3])).\(String(c[4...7]))."
}

// MARK: - Reader

enum ReadStep: Int, CaseIterable {
    case detect, document, personal, address, photo
    var title: String {
        switch self {
        case .detect: return "Prepoznavanje kartice"
        case .document: return "Podaci o dokumentu"
        case .personal: return "Lični podaci"
        case .address: return "Adresa"
        case .photo: return "Fotografija"
        }
    }
}

struct CardReader {
    let io: CardIO
    var progress: (ReadStep) -> Void = { _ in }

    // ATRs from Bas Celik card/atr.go and card/*.go
    static let apolloATR: [UInt8] = [0x3B, 0xB9, 0x18, 0x00, 0x81, 0x31, 0xFE, 0x9E, 0x80, 0x73, 0xFF, 0x61, 0x40, 0x83, 0x00, 0x00, 0x00, 0xDF]
    static let medicalOnlyATRs: [[UInt8]] = [
        [0x3B, 0xF4, 0x13, 0x00, 0x00, 0x81, 0x31, 0xFE, 0x45, 0x52, 0x46, 0x5A, 0x4F, 0xED],
        [0x3B, 0x9E, 0x97, 0x80, 0x31, 0xFE, 0x45, 0x53, 0x43, 0x45, 0x20, 0x38, 0x2E, 0x30, 0x2D, 0x43, 0x31, 0x56, 0x30, 0x0D, 0x0A, 0x6E],
    ]

    static let vehicleOnlyATRs: [[UInt8]] = [
        [0x3B, 0xDB, 0x96, 0x00, 0x80, 0xB1, 0xFE, 0x45, 0x1F, 0x83, 0x00, 0x31, 0xC0, 0x64, 0x1A, 0x18, 0x01, 0x00, 0x0F, 0x90, 0x00, 0x52],
        [0x3B, 0x9D, 0x13, 0x81, 0x31, 0x60, 0x37, 0x80, 0x31, 0xC0, 0x69, 0x4D, 0x54, 0x43, 0x4F, 0x53, 0x73, 0x02, 0x02, 0x04, 0x40],
        [0x3B, 0x9D, 0x13, 0x81, 0x31, 0x60, 0x37, 0x80, 0x31, 0xC0, 0x69, 0x4D, 0x54, 0x43, 0x4F, 0x53, 0x73, 0x02, 0x05, 0x04, 0x47],
        [0x3B, 0x9D, 0x18, 0x81, 0x31, 0xFC, 0x35, 0x80, 0x31, 0xC0, 0x69, 0x4D, 0x54, 0x43, 0x4F, 0x53, 0x73, 0x02, 0x05, 0x02, 0xD4],
    ]

    func read() async throws -> CardDocument {
        progress(.detect)
        if io.atr == Self.apolloATR {
            return try await readID(header: 6)
        }
        let vehicleOnly = Self.vehicleOnlyATRs.contains(io.atr)
        if !vehicleOnly, !Self.medicalOnlyATRs.contains(io.atr), (try? await initGemalto()) == true {
            return try await readID(header: 4)
        }
        if !vehicleOnly, (try? await initMedical()) == true {
            return try await readMedical()
        }
        if (try? await initVehicle()) == true {
            return try await readVehicle()
        }
        throw CardError.unknownCard(io.atr.map { String(format: "%02X", $0) }.joined())
    }

    // MARK: ID card (Apollo and Gemalto)

    private func initGemalto() async throws -> Bool {
        // SERID, SERIF (foreigner), SERRP (residence permit)
        for app: [UInt8] in [[0x49, 0x44], [0x49, 0x46], [0x52, 0x50]] {
            let aid: [UInt8] = [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52] + app + [0x01]
            if APDU.ok(try await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x00, data: aid))) { return true }
        }
        return false
    }

    private func readBinary(_ offset: Int, _ length: Int) async throws -> [UInt8] {
        let rsp = try await io.transmit(APDU.build(0x00, 0xB0, UInt8(offset >> 8 & 0xFF), UInt8(offset & 0xFF), le: min(length, 0xFF)))
        guard rsp.count >= 2 else { throw CardError.io("čitanje") }
        return Array(rsp.dropLast(2))
    }

    /// Reads an ID file. Apollo has a 6-byte header (length at 4), Gemalto 4 bytes (length at 2).
    private func readIDFile(_ name: [UInt8], header: Int) async throws -> [UInt8] {
        let sel = try await io.transmit(APDU.build(0x00, 0xA4, 0x08, 0x00, data: name, le: 4))
        guard APDU.ok(sel) else { throw CardError.io("izbor fajla") }
        let h = try await readBinary(0, header)
        guard h.count >= header else { throw CardError.io("zaglavlje fajla") }
        return try await readBody(offset: header, length: Int(h[header - 2]) | Int(h[header - 1]) << 8, chunk: 0xFF)
    }

    private func readBody(offset: Int, length: Int, chunk: Int) async throws -> [UInt8] {
        var out: [UInt8] = [], off = offset, left = length
        while left > 0 {
            let d = try await readBinary(off, min(left, chunk))
            if d.isEmpty { break }
            out += d; off += d.count; left -= d.count
        }
        return out
    }

    private func readID(header: Int) async throws -> CardDocument {
        progress(.document)
        let doc = try TLV.parse(try await readIDFile([0x0F, 0x02], header: header))
        progress(.personal)
        let per = try TLV.parse(try await readIDFile([0x0F, 0x03], header: header))
        progress(.address)
        let res = try TLV.parse(try await readIDFile([0x0F, 0x04], header: header))
        progress(.photo)
        let photo = try await readIDFile([0x0F, 0x06], header: header)
        return IDCard.make(document: doc, personal: per, residence: res,
                           photo: photo.count > 4 ? Data(photo.dropFirst(4)) : nil)
    }

    // MARK: Medical card (RFZO)

    /// Some RFZO cards answer SELECT with 61xx; finish it with GET RESPONSE.
    private func selectMedical(_ p1: UInt8, _ name: [UInt8]) async throws {
        var cmd = APDU.build(0x00, 0xA4, p1, 0x00, data: name)
        for _ in 0..<16 {
            let rsp = try await io.transmit(cmd)
            guard rsp.count >= 2 else { throw CardError.io("izbor fajla") }
            let sw = rsp.suffix(2)
            if sw.first != 0x61 {
                guard APDU.ok(rsp) else { throw CardError.io("izbor fajla") }
                return
            }
            cmd = [0x00, 0xC0, 0x00, 0x00, sw.last!]
        }
        throw CardError.io("izbor fajla")
    }

    private func initMedical() async throws -> Bool {
        try await selectMedical(0x04, [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x56, 0x53, 0x5A, 0x4B, 0x01])
        let f = try TLV.parse(try await readMedicalFile([0x0D, 0x01]))
        return TLV.utf16(f, 1553) == "Републички фонд за здравствено осигурање"
    }

    private func readMedicalFile(_ name: [UInt8]) async throws -> [UInt8] {
        try await selectMedical(0x00, name)
        let h = try await readBinary(0, 4)
        guard h.count >= 4 else { throw CardError.io("zaglavlje fajla") }
        // Some readers return nothing for larger RFZO reads, so read 32 bytes at a time.
        return try await readBody(offset: 4, length: Int(h[2]) | Int(h[3]) << 8, chunk: 32)
    }

    private func readMedical() async throws -> CardDocument {
        progress(.document)
        let doc = try TLV.parse(try await readMedicalFile([0x0D, 0x01]))
        progress(.personal)
        let fixed = try TLV.parse(try await readMedicalFile([0x0D, 0x02]))
        let variable = try TLV.parse(try await readMedicalFile([0x0D, 0x03]))
        progress(.address)
        let admin = try TLV.parse(try await readMedicalFile([0x0D, 0x04]))
        return MedicalCard.make(document: doc, fixed: fixed, variable: variable, admin: admin)
    }

    // MARK: Vehicle registration card (saobraćajna dozvola)

    /// Three known applet sets, reverse-engineered from the official reader (via Bas Celik).
    private func initVehicle() async throws -> Bool {
        let sets: [[[UInt8]]] = [
            [[0xA0, 0x00, 0x00, 0x01, 0x51, 0x00, 0x00],
             [0xA0, 0x00, 0x00, 0x00, 0x77, 0x01, 0x08, 0x00, 0x07, 0x00, 0x00, 0xFE, 0x00, 0x00, 0x01, 0x00],
             [0xA0, 0x00, 0x00, 0x00, 0x77, 0x01, 0x08, 0x00, 0x07, 0x00, 0x00, 0xFE, 0x00, 0x00, 0xAD, 0xF2]],
            [[0xA0, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00],
             [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, 0x56, 0x4C, 0x04, 0x02, 0x01],
             [0xA0, 0x00, 0x00, 0x00, 0x77, 0x01, 0x08, 0x00, 0x07, 0x00, 0x00, 0xFE, 0x00, 0x00, 0xAD, 0xF2]],
            [[0xA0, 0x00, 0x00, 0x00, 0x18, 0x43, 0x4D, 0x00],
             [0xA0, 0x00, 0x00, 0x00, 0x18, 0x34, 0x14, 0x01, 0x00, 0x65, 0x56, 0x4C, 0x2D, 0x30, 0x30, 0x31],
             [0xA0, 0x00, 0x00, 0x00, 0x18, 0x65, 0x56, 0x4C, 0x2D, 0x30, 0x30, 0x31]],
        ]
        for set in sets {
            guard APDU.ok(try await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x00, data: set[0]))) else { continue }
            _ = try await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x00, data: set[1]))
            _ = try await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x0C, data: set[2]))
            return true
        }
        return false
    }

    private func readVehicleFile(_ name: [UInt8]) async throws -> [UInt8] {
        guard APDU.ok(try await io.transmit(APDU.build(0x00, 0xA4, 0x02, 0x04, data: name))) else {
            throw CardError.io("izbor fajla")
        }
        let h = try await readBinary(0, 0x20)
        guard h.count >= 2 else { throw CardError.io("zaglavlje fajla") }
        let offset = Int(h[1]) + 2
        guard offset < h.count, let tag = BER.tag(Array(h[offset...])),
              offset + tag.size < h.count, let len = BER.length(Array(h[(offset + tag.size)...])) else {
            throw CardError.io("zaglavlje fajla")
        }
        return try await readBody(offset: offset, length: len.value + tag.size + len.size, chunk: 0x64)
    }

    private func readVehicle() async throws -> CardDocument {
        var tree = BER.Node()
        let steps: [ReadStep] = [.document, .personal, .address, .address]
        for i in 0..<4 {
            progress(steps[i])
            tree.merge(try BER.parse(try await readVehicleFile([0xD0, UInt8(i * 0x10 + 1)])))
        }
        return VehicleCard.make(tree)
    }

    // MARK: PIN (Gemalto ID cards only)

    private func selectCrypto() async throws {
        let aid: [UInt8] = [0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35]
        guard try await initGemalto(),
              APDU.ok(try await io.transmit(APDU.build(0x00, 0xA4, 0x04, 0x00, data: aid))) else {
            throw CardError.notSupported
        }
    }

    static func triesLeft(_ rsp: [UInt8]) -> Int? {
        switch Array(rsp.suffix(2)) {
        case [0x63, 0xC0], [0x69, 0x83]: return 0
        case [0x63, 0xC1]: return 1
        case [0x63, 0xC2]: return 2
        case [0x63, 0xC3]: return 3
        default: return nil
        }
    }

    static func validPIN(_ p: String) -> Bool { (4...8).contains(p.count) && p.allSatisfy { $0.isASCII && $0.isNumber } }
    static func padPIN(_ p: String) -> [UInt8] { Array((Array(p.utf8) + [UInt8](repeating: 0, count: 8)).prefix(8)) }

    /// VERIFY without data only reports the counter, it never uses up a try.
    func pinTriesLeft() async throws -> Int? {
        try await selectCrypto()
        return Self.triesLeft(try await io.transmit(APDU.build(0x00, 0x20, 0x00, 0x80)))
    }

    /// Certificates on the card (PKCS#15 index 8FFF, class 1 entries: 6-byte header, then zlib).
    /// Same layout the card driver uses (Extension/Token.swift).
    func certificates() async throws -> [CertInfo] {
        try await identities().map(\.cert)
    }

    /// Certificates paired with their private key files by the 20-byte id in the meta files.
    /// Class 2 entries are public key files that name their private key at bytes 3..4.
    func identities() async throws -> [(cert: CertInfo, keyFile: [UInt8]?)] {
        try await selectCrypto()
        let index = try await readEF([0x8F, 0xFF])
        guard index.count >= 2 else { return [] }
        let count = min(Int(index[0]) | Int(index[1]) << 8, (index.count - 2) / 2)
        var certs: [(id: [UInt8], cert: CertInfo)] = []
        var keys: [[UInt8]: [UInt8]] = [:]
        for i in 0..<count {
            let p = 2 + 2 * i
            guard let meta = try? await readEF([index[p + 1], index[p]]), meta.count >= 4 else { continue }
            let labelEnd = 4 + Int(meta[3])
            let id: [UInt8] = labelEnd + 21 <= meta.count && meta[labelEnd] == 20 ? Array(meta[labelEnd + 1..<labelEnd + 21]) : []
            switch meta[0] {
            case 0x01:
                guard let raw = try? await readEF([meta[1], meta[2]]), raw.count > 8,
                      let der = try? (Data(raw[8...]) as NSData).decompressed(using: .zlib) as Data,
                      let info = CertInfo(der: der) else { continue }
                certs.append((id, info))
            case 0x02:
                guard !id.isEmpty, let pub = try? await readEF([meta[1], meta[2]]), pub.count >= 5, pub[0] == 0x00, pub[1] == 0x05 else { continue }
                keys[id] = [pub[3], pub[4]]
            default: break
            }
        }
        return certs.map { ($0.cert, $0.id.isEmpty ? nil : keys[$0.id]) }
    }

    /// Raw RSA with a card key: VERIFY, MSE SET, PSO COMPUTE DIGITAL SIGNATURE (same APDUs as the driver).
    /// Never sends the PIN when one try or none is left: the last try stays with the user.
    /// VERIFY with the PIN in the PKCS#15 applet. Never sent when one try or none is left.
    func verifyPIN(_ pin: String) async throws {
        guard Self.validPIN(pin) else { throw CardError.pinInvalid }
        try await selectCrypto()
        switch Self.triesLeft(try await io.transmit(APDU.build(0x00, 0x20, 0x00, 0x80))) {
        case 0?: throw CardError.pinBlocked
        case 1?: throw CardError.pinLastTry
        default: break
        }
        let v = try await io.transmit(APDU.build(0x00, 0x20, 0x00, 0x80, data: Self.padPIN(pin)))
        guard APDU.ok(v) else {
            let n = Self.triesLeft(v) ?? -1
            throw n == 0 ? CardError.pinBlocked : CardError.pinWrong(triesLeft: max(n, 0))
        }
    }

    func signRaw(_ block: [UInt8], keyFile: [UInt8], pin: String) async throws -> [UInt8] {
        guard keyFile.count == 2, (128...256).contains(block.count) else { throw CardError.notSupported }
        try await verifyPIN(pin)
        let mse = try await io.transmit(APDU.build(0x00, 0x22, 0x41, 0xB6, data: [0x80, 0x01, 0x00, 0x84, 0x02] + keyFile))
        guard APDU.ok(mse) else { throw CardError.io("izbor ključa") }
        let pso = try await io.transmit(APDU.build(0x00, 0x2A, 0x9E, block[0], data: Array(block[1...]), le: 256))
        guard APDU.ok(pso), pso.count > 2 else { throw CardError.io("potpis") }
        return Array(pso.dropLast(2))
    }

    /// Selects an elementary file in the current applet and reads it whole (size from the FCI).
    private func readEF(_ name: [UInt8]) async throws -> [UInt8] {
        let fci = try await io.transmit(APDU.build(0x00, 0xA4, 0x00, 0x00, data: name, le: 0xFF))
        guard APDU.ok(fci), fci.count >= 6 else { throw CardError.io("izbor fajla") }
        return try await readBody(offset: 0, length: Int(fci[2]) << 8 | Int(fci[3]), chunk: 0xFF)
    }

    func changePIN(old: String, new: String) async throws {
        guard Self.validPIN(old), Self.validPIN(new) else { throw CardError.pinInvalid }
        try await selectCrypto()
        let v = try await io.transmit(APDU.build(0x00, 0x20, 0x00, 0x80, data: Self.padPIN(old)))
        guard APDU.ok(v) else {
            let n = Self.triesLeft(v) ?? -1
            throw n == 0 ? CardError.pinBlocked : CardError.pinWrong(triesLeft: max(n, 0))
        }
        let c = try await io.transmit(APDU.build(0x00, 0x24, 0x00, 0x80, data: Self.padPIN(old) + Self.padPIN(new)))
        guard APDU.ok(c) else { throw CardError.io("promena PIN-a") }
    }
}

// MARK: - BER (vehicle cards)

enum BER {
    struct Node {
        var children: [UInt32: Node] = [:]
        var value: [UInt8]?

        /// Constructed nodes merge, primitive values are replaced.
        mutating func merge(_ other: Node) {
            for (tag, child) in other.children {
                if child.value != nil || children[tag] == nil { children[tag] = child }
                else { children[tag]!.merge(child) }
            }
        }

        func string(_ path: UInt32...) -> String {
            var n = self
            for t in path { guard let c = n.children[t] else { return "" }; n = c }
            return String(decoding: n.value ?? [], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func tag(_ d: [UInt8]) -> (value: UInt32, primitive: Bool, size: Int)? {
        guard let b0 = d.first else { return nil }
        let primitive = b0 & 0x20 == 0
        if b0 & 0x1F != 0x1F { return (UInt32(b0), primitive, 1) }
        if d.count >= 2, d[1] & 0x80 == 0 { return (UInt32(b0) << 8 | UInt32(d[1]), primitive, 2) }
        if d.count >= 3 { return (UInt32(b0) << 16 | UInt32(d[1]) << 8 | UInt32(d[2]), primitive, 3) }
        return nil
    }

    static func length(_ d: [UInt8]) -> (value: Int, size: Int)? {
        guard let b0 = d.first else { return nil }
        if b0 < 0x80 { return (Int(b0), 1) }
        let n = Int(b0 & 0x7F)
        guard (1...4).contains(n), d.count > n else { return nil }
        return (d[1...n].reduce(0) { $0 << 8 | Int($1) }, n + 1)
    }

    static func parse(_ d: [UInt8]) throws -> Node {
        var node = Node(), i = 0
        while i < d.count {
            guard let t = tag(Array(d[i...])) else { throw CardError.io("BER oznaka") }
            i += t.size
            guard i < d.count, let l = length(Array(d[i...])) else { throw CardError.io("BER dužina") }
            i += l.size
            guard i + l.value <= d.count else { throw CardError.io("BER podaci") }
            let v = Array(d[i..<i + l.value])
            i += l.value
            let child = t.primitive ? Node(value: v) : try parse(v)
            if t.primitive || node.children[t.value] == nil { node.children[t.value] = child }
            else { node.children[t.value]!.merge(child) }
        }
        return node
    }
}

/// YYYYMMDD to DD.MM.YYYY.
func formatYMD(_ s: String) -> String {
    let c = Array(s)
    guard c.count == 8 else { return s }
    return "\(String(c[6...7])).\(String(c[4...5])).\(String(c[0...3]))."
}
