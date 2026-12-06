// Card dump (--dump): saves everything a card gives without a PIN, so a card we hold for a few
// hours (oruzni list) can be developed against later as a virtual card.
// Safety: the transport refuses every instruction except SELECT, READ BINARY, READ RECORD,
// GET RESPONSE and GET DATA. VERIFY, signing and writes can never reach the card.
import CryptoKit
import CryptoTokenKit
import Foundation

/// Records every exchange and refuses anything that could change the card or use a PIN try.
final class RecordingIO: CardIO {
    static let allowed: Set<UInt8> = [0xA4, 0xB0, 0xB2, 0xC0, 0xCA]
    let inner: CardIO
    var atr: [UInt8] { inner.atr }
    private(set) var log: [(cmd: [UInt8], rsp: [UInt8])] = []
    private(set) var misses = 0
    init(_ inner: CardIO) { self.inner = inner }

    func transmit(_ apdu: [UInt8]) async throws -> [UInt8] {
        guard apdu.count >= 4, Self.allowed.contains(apdu[1]) else { throw CardError.notSupported }
        let rsp = try await inner.transmit(apdu)
        if rsp == [0x6A, 0x82] || rsp == [0x6A, 0x86] { misses += 1 } else { log.append((apdu, rsp)) }
        return rsp
    }
}

struct CardDump: Codable {
    struct File: Codable, Equatable {
        var fcp: String = ""
        var data: String = ""            // hex, whole file as READ BINARY returned it
        var records: [String] = []
        var note: String?                // "protected", "zeroed", ...
    }
    var format = 1
    var created = ISO8601DateFormatter().string(from: Date())
    var app = Repo.version
    var reader = ""
    var atr = ""
    var full = false
    var seconds = 0
    var document: String?                // DocumentKind the app recognised, nil when unknown
    var apps: [String: String] = [:]     // AID hex -> FCI hex ("" for MF context)
    var files: [String: [String: File]] = [:]   // AID hex ("MF" before any app) -> FID hex -> file
    var transcript: [[String]]?          // [command, response] hex, misses left out; dropped when anonymized
    var misses = 0
}

enum Hex {
    static func s(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined() }
    static func b(_ s: String) -> [UInt8] {
        var out: [UInt8] = [], i = s.startIndex
        while let j = s.index(i, offsetBy: 2, limitedBy: s.endIndex), i != s.endIndex { out.append(UInt8(s[i..<j], radix: 16) ?? 0); i = j }
        return out
    }
}

enum Dump {
    /// AIDs the app knows, plus common platform ones. Selecting an AID never changes the card.
    static let knownAIDs: [[UInt8]] = {
        let ser: [UInt8] = [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52]
        return [ser + [0x49, 0x44, 0x01], ser + [0x49, 0x46, 0x01], ser + [0x52, 0x50, 0x01],
                ser + [0x56, 0x53, 0x5A, 0x4B, 0x01], ser + [0x56, 0x4C, 0x04, 0x02, 0x01],
                [0xA0, 0x00, 0x00, 0x00, 0x63, 0x50, 0x4B, 0x43, 0x53, 0x2D, 0x31, 0x35],     // PKCS#15
                [0xA0, 0x00, 0x00, 0x01, 0x51, 0x00, 0x00], [0xA0, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00],
                [0xA0, 0x00, 0x00, 0x00, 0x18, 0x43, 0x4D, 0x00],                              // card managers
                [0xA0, 0x00, 0x00, 0x00, 0x77, 0x01, 0x08, 0x00, 0x07, 0x00, 0x00, 0xFE, 0x00, 0x00, 0x01, 0x00],
                [0xA0, 0x00, 0x00, 0x00, 0x77, 0x01, 0x08, 0x00, 0x07, 0x00, 0x00, 0xFE, 0x00, 0x00, 0xAD, 0xF2],
                [0xA0, 0x00, 0x00, 0x00, 0x18, 0x34, 0x14, 0x01, 0x00, 0x65, 0x56, 0x4C, 0x2D, 0x30, 0x30, 0x31],
                [0xA0, 0x00, 0x00, 0x00, 0x18, 0x65, 0x56, 0x4C, 0x2D, 0x30, 0x30, 0x31],
                [0xA0, 0x00, 0x00, 0x02, 0x47, 0x10, 0x01]]                                    // ICAO eMRTD
    }()
    /// Right-truncated AIDs: SELECT first (P2 00), then next occurrence (P2 02) lists hidden applets.
    static let prefixes: [[UInt8]] = [[0xF3, 0x81, 0x00, 0x00, 0x02], [0xF3, 0x81], [0xA0, 0x00, 0x00, 0x00], [0xA0, 0x00, 0x00, 0x01],
                                      [0xA0, 0x00, 0x00, 0x02], [0xD2, 0x76, 0x00, 0x00], [0xE8, 0x28, 0xBD, 0x08, 0x0F]]
    /// High bytes tried in the quick scan (256 file ids each); --full tries all 65 536.
    static let quickHigh: [UInt8] = [0x00, 0x01, 0x02, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x1F, 0x2F, 0x3F, 0x40, 0x50,
                                     0x5F, 0x6F, 0x7F, 0x8F, 0xA0, 0xC0, 0xD0, 0xDF, 0xE0, 0xEF, 0xFF]

    /// Runs the whole capture on any CardIO. `say` reports progress for the terminal.
    static func capture(_ base: CardIO, reader: String = "", full: Bool = false, say: (String) -> Void = { _ in }) async -> CardDump {
        let io = RecordingIO(base)
        let start = Date()
        var dump = CardDump(reader: reader, atr: Hex.s(base.atr), full: full)

        // 1. The app's own reading path first, so the replay answers exactly what CardReader asks.
        say("čitam kao aplikacija")
        if let d = try? await CardReader(io: io).read() { dump.document = d.kind.rawValue }
        _ = try? await CardReader(io: io).identities()

        // 2. Applications
        say("tražim aplikacije na čipu")
        var aids: [[UInt8]] = []
        func add(_ aid: [UInt8]) { if !aid.isEmpty, !aids.contains(aid) { aids.append(aid) } }
        for aid in knownAIDs where await select(io, aid: aid) != nil { add(aid) }
        for p in prefixes {
            var seen = Set<[UInt8]>(), p2: UInt8 = 0x00
            for _ in 0..<32 {
                guard let fci = await select(io, aid: p, p2: p2), let full = tag(0x84, in: fci), seen.insert(full).inserted else { break }
                add(full); p2 = 0x02
            }
        }
        // MUP pattern "SER" + two letters + 01 (SERID, SERIF, SERRP use it)
        for a in UInt8(0x41)...0x5A { for b in UInt8(0x41)...0x5A {
            let aid: [UInt8] = [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, a, b, 0x01]
            if await select(io, aid: aid) != nil { add(aid) }
        } }
        if full {   // three letters: 17 576 selects
            for a in UInt8(0x41)...0x5A { for b in UInt8(0x41)...0x5A { for c in UInt8(0x41)...0x5A {
                let aid: [UInt8] = [0xF3, 0x81, 0x00, 0x00, 0x02, 0x53, 0x45, 0x52, a, b, c, 0x01]
                if await select(io, aid: aid) != nil { add(aid) }
            } } }
        }
        // EF.DIR under the MF lists applications too
        if await selectMF(io), await selectFID(io, [0x2F, 0x00], p1: 0x00) != nil {
            for r in await readRecords(io) { if let aid = tag(0x4F, in: Hex.b(r)) { add(aid) } }
        }

        // 3. Files in the MF and in every application
        let highs = full ? Array(UInt8(0)...0xFF) : quickHigh
        let contexts: [[UInt8]?] = [nil] + aids.map { Optional($0) }
        for (n, ctx) in contexts.enumerated() {
            say("fajlovi \(n + 1)/\(contexts.count): " + (ctx.map(Hex.s) ?? "MF"))
            func enter() async -> Bool { if let ctx { return await select(io, aid: ctx) != nil } else { return await selectMF(io) } }
            guard await enter() else { continue }
            for mode: (UInt8, UInt8) in [(0x00, 0x00), (0x02, 0x04)] {
                var hits = 0
                for hi in highs { for lo in UInt8(0)...0xFF {
                    let fid = [hi, lo]
                    if ctx == nil && fid == [0x3F, 0x00] { continue }
                    guard await selectFID(io, fid, p1: mode.0, p2: mode.1) != nil else { continue }
                    hits += 1
                    _ = await readBinary(io)
                    _ = await readRecords(io)
                    _ = await enter()       // the hit may have been a DF: go back
                } }
                if hits > 0 { break }       // second select mode only when the first finds nothing
            }
        }
        // GET DATA: chip production data (CPLC), harmless
        _ = try? await io.transmit([0x80, 0xCA, 0x9F, 0x7F, 0x00])

        dump.seconds = Int(Date().timeIntervalSince(start))
        dump.misses = io.misses
        dump.transcript = io.log.map { [Hex.s($0.cmd), Hex.s($0.rsp)] }
        rebuild(&dump)
        return dump
    }

    // MARK: Commands (all through RecordingIO)

    /// SELECT by AID. Returns the FCI (maybe empty) on success.
    static func select(_ io: CardIO, aid: [UInt8], p2: UInt8 = 0x00) async -> [UInt8]? {
        await finish(io, APDU.build(0x00, 0xA4, 0x04, p2, data: aid, le: 256))
    }

    static func selectMF(_ io: CardIO) async -> Bool {
        await finish(io, APDU.build(0x00, 0xA4, 0x00, 0x00, data: [0x3F, 0x00])) != nil
    }

    static func selectFID(_ io: CardIO, _ fid: [UInt8], p1: UInt8, p2: UInt8 = 0x00) async -> [UInt8]? {
        await finish(io, APDU.build(0x00, 0xA4, p1, p2, data: fid))
    }

    /// Sends a command and completes 61xx with GET RESPONSE and 6Cxx with the right Le.
    static func finish(_ io: CardIO, _ cmd: [UInt8]) async -> [UInt8]? {
        var cmd = cmd, data: [UInt8] = []
        for _ in 0..<16 {
            guard let rsp = try? await io.transmit(cmd), rsp.count >= 2 else { return nil }
            let sw1 = rsp[rsp.count - 2], sw2 = rsp[rsp.count - 1]
            data += rsp.dropLast(2)
            switch sw1 {
            case 0x90, 0x62, 0x63: return data
            case 0x61: cmd = [0x00, 0xC0, 0x00, 0x00, sw2]
            case 0x6C: cmd = Array(cmd.prefix(cmd.count == 4 ? 4 : cmd.count - 1)) + [sw2]; data = []
            default: return nil
            }
        }
        return nil
    }

    /// Reads the selected EF until the card says it ended. Some readers return nothing for
    /// large reads (RFZO), so an empty first answer retries with 32-byte chunks.
    static func readBinary(_ io: CardIO, limit: Int = 65_536) async -> [UInt8] {
        for chunk in [0xF0, 0x20] {
            var out: [UInt8] = []
            while out.count < limit {
                guard out.count <= 0x7FFF,
                      let rsp = try? await io.transmit(APDU.build(0x00, 0xB0, UInt8(out.count >> 8), UInt8(out.count & 0xFF), le: chunk)),
                      rsp.count >= 2 else { break }
                let sw = Array(rsp.suffix(2)), d = Array(rsp.dropLast(2))
                if sw[0] == 0x6C, sw[1] > 0 {   // fewer bytes left than asked
                    if let r = try? await io.transmit(APDU.build(0x00, 0xB0, UInt8(out.count >> 8), UInt8(out.count & 0xFF), le: Int(sw[1]))) { out += r.dropLast(2) }
                    break
                }
                out += d
                if d.count < chunk || !(sw == [0x90, 0x00]) { break }
            }
            if !out.isEmpty { return out }
        }
        return []
    }

    static func readRecords(_ io: CardIO) async -> [String] {
        var out: [String] = []
        for n in UInt8(1)...254 {
            guard let rsp = try? await io.transmit(APDU.build(0x00, 0xB2, n, 0x04, le: 256)), APDU.ok(rsp) else { break }
            out.append(Hex.s(Array(rsp.dropLast(2))))
        }
        return out
    }

    /// First value of a BER tag anywhere in a constructed template (FCI 6F/62, EF.DIR 61).
    static func tag(_ tagByte: UInt8, in d: [UInt8]) -> [UInt8]? {
        var i = 0
        while i + 1 < d.count {
            let tg = d[i]
            var t = 1   // multi-byte tags (5F2D, 9F7F, BF0C) only skip, they never match `t`
            if tg & 0x1F == 0x1F { while i + t < d.count, d[i + t] & 0x80 != 0 { t += 1 }; t += 1 }
            guard i + t < d.count else { return nil }
            var len = Int(d[i + t]), h = t + 1
            if len == 0x81, i + t + 1 < d.count { len = Int(d[i + t + 1]); h = t + 2 }
            if len == 0x82, i + t + 2 < d.count { len = Int(d[i + t + 1]) << 8 | Int(d[i + t + 2]); h = t + 3 }
            guard i + h + len <= d.count else { return nil }
            let v = Array(d[(i + h)..<(i + h + len)])
            if t == 1, tg == tagByte { return v }
            if t == 1, [0x6F, 0x62, 0x61, 0xA5].contains(tg), let inner = tag(tagByte, in: v) { return inner }
            i += h + len
        }
        return nil
    }

    // MARK: Files from the transcript

    /// Rebuilds apps and files from the transcript: every successful SELECT and READ, from both the
    /// app's reading path and the scan. The replay card serves these files.
    static func rebuild(_ dump: inout CardDump) {
        var app = "MF", fid: String?, pending: (kind: UInt8, key: String)?
        func file(_ f: String) -> CardDump.File { dump.files[app]?[f] ?? CardDump.File() }
        func put(_ f: String, _ v: CardDump.File) { dump.files[app, default: [:]][f] = v }
        for pair in dump.transcript ?? [] {
            let c = Hex.b(pair[0]), r = Hex.b(pair[1])
            guard c.count >= 4, r.count >= 2 else { continue }
            let ok = APDU.ok(r) || r[r.count - 2] == 0x61 || r[r.count - 2] == 0x62
            let body = Array(r.dropLast(2))
            switch c[1] {
            case 0xA4 where ok && c.count >= 5:
                let name = Array(c[5..<min(c.count, 5 + Int(c[4]))])
                if c[2] == 0x04 {
                    let full = tag(0x84, in: body).map(Hex.s) ?? Hex.s(name)
                    app = full; fid = nil
                    if dump.apps[full] == nil || !body.isEmpty { dump.apps[full] = Hex.s(body) }
                    pending = (0x04, full)
                } else if name == [0x3F, 0x00] {
                    app = "MF"; fid = nil
                } else {
                    let f = Hex.s(name); fid = f
                    var v = file(f); if !body.isEmpty { v.fcp = Hex.s(body) }; put(f, v)
                    pending = (0x00, f)
                }
            case 0xC0 where APDU.ok(r) && !body.isEmpty:
                if let p = pending {
                    if p.kind == 0x04 { dump.apps[p.key] = Hex.s(body) } else { var v = file(p.key); v.fcp = Hex.s(body); put(p.key, v) }
                }
            case 0xB0:
                guard let f = fid else { continue }
                var v = file(f)
                if APDU.ok(r) || r[r.count - 2] == 0x62 {
                    var d = Hex.b(v.data)
                    let off = Int(c[2]) << 8 | Int(c[3])
                    if d.count < off + body.count { d += [UInt8](repeating: 0, count: off + body.count - d.count) }
                    d.replaceSubrange(off..<(off + body.count), with: body)
                    v.data = Hex.s(d)
                } else if r.suffix(2) == [0x69, 0x82] { v.note = "protected" }
                put(f, v)
            case 0xB2 where APDU.ok(r):
                guard let f = fid else { continue }
                var v = file(f); let n = Int(c[2])
                while v.records.count < n { v.records.append("") }
                v.records[n - 1] = Hex.s(body); put(f, v)
            default: break
            }
        }
    }

    // MARK: Storage (encrypted, outside the repo)

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/eIsprava snimci kartica", isDirectory: true)
    }
    static var keyFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/kredencijali/eIsprava-snimci-kartica-kljuc")
    }

    /// AES-GCM key kept in the credentials folder (chmod 600); created on first use.
    static func key() throws -> SymmetricKey {
        let fm = FileManager.default
        if let b64 = try? String(contentsOf: keyFile, encoding: .utf8), let d = Data(base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return SymmetricKey(data: d)
        }
        let k = SymmetricKey(size: .bits256)
        try fm.createDirectory(at: keyFile.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try k.withUnsafeBytes { Data($0) }.base64EncodedString().write(to: keyFile, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
        return k
    }

    static func save(_ dump: CardDump) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let sealed = try AES.GCM.seal(try enc.encode(dump), using: try key()).combined!
        let stamp = dump.created.replacingOccurrences(of: ":", with: "-")
        let url = folder.appendingPathComponent("\(stamp)-\(dump.document ?? "nepoznata")-\(dump.atr.prefix(12)).eisprava-snimak")
        try sealed.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    /// Opens an encrypted dump, or a plain JSON one (anonymized fixtures).
    static func load(_ url: URL) throws -> CardDump {
        let raw = try Data(contentsOf: url)
        let json = raw.first == UInt8(ascii: "{") ? raw : try AES.GCM.open(AES.GCM.SealedBox(combined: raw), using: try key())
        return try JSONDecoder().decode(CardDump.self, from: json)
    }

    // MARK: Anonymize

    /// Same structure, no personal data: values inside known TLV formats are replaced with filler of
    /// the same byte length, everything else (photos, certificates, unknown formats) is zeroed.
    /// The transcript goes, because it holds the original bytes.
    static func anonymize(_ dump: CardDump) -> CardDump {
        var d = dump
        d.transcript = nil
        d.reader = ""
        for (app, files) in d.files { for (fid, f) in files {
            var v = f
            let data = Hex.b(f.data)
            let jpeg = data.prefix(16).indices.contains { data.count > $0 + 2 && data[$0] == 0xFF && data[$0 + 1] == 0xD8 && data[$0 + 2] == 0xFF }
            if !jpeg, let a = anonSimpleTLV(data) ?? anonBER(data) ?? anonVehicle(data) { v.data = Hex.s(a) } else if !data.isEmpty { v.data = Hex.s([UInt8](repeating: 0, count: data.count)); v.note = "zeroed" }
            v.records = f.records.map { r in let b = Hex.b(r); return Hex.s(anonBER(b) ?? [UInt8](repeating: 0, count: b.count)) }
            d.files[app]?[fid] = v
        } }
        return d
    }

    /// MUP simple TLV: header of 4 or 6 bytes with the body length in its last two, then
    /// records of 2-byte tag, 2-byte length (both little-endian), value.
    static func anonSimpleTLV(_ d: [UInt8]) -> [UInt8]? {
        for header in [4, 6] where d.count > header {
            let len = Int(d[header - 2]) | Int(d[header - 1]) << 8
            guard len > 0, header + len <= d.count else { continue }
            var out = Array(d.prefix(header)), i = header, end = header + len, ok = true
            while i < end {
                guard i + 4 <= end else { ok = false; break }
                let l = Int(d[i + 2]) | Int(d[i + 3]) << 8
                guard i + 4 + l <= end else { ok = false; break }
                out += d[i..<(i + 4)] + filler(Array(d[(i + 4)..<(i + 4 + l)]))
                i += 4 + l
            }
            if ok, i == end { return out + [UInt8](repeating: 0, count: d.count - end) }
        }
        return nil
    }

    /// Vehicle card files: byte 1 is the header length, BER-TLV follows. Header bytes other
    /// than that length are zeroed.
    static func anonVehicle(_ d: [UInt8]) -> [UInt8]? {
        guard d.count > 2 else { return nil }
        let off = Int(d[1]) + 2
        guard off < d.count, let body = anonBER(Array(d[off...])) else { return nil }
        var head = [UInt8](repeating: 0, count: off); head[1] = d[1]
        return head + body
    }

    /// BER-TLV (vehicle card): tags and lengths stay, primitive values become filler.
    static func anonBER(_ d: [UInt8]) -> [UInt8]? {
        func walk(_ s: ArraySlice<UInt8>) -> [UInt8]? {
            var out: [UInt8] = [], i = s.startIndex
            while i < s.endIndex {
                if s[i] == 0x00 || s[i] == 0xFF { out.append(s[i]); i += 1; continue }   // padding
                guard let t = BER.tag(Array(s[i...])), i + t.size < s.endIndex, let l = BER.length(Array(s[(i + t.size)...])) else { return nil }
                let vs = i + t.size + l.size, ve = vs + l.value
                guard ve <= s.endIndex else { return nil }
                out += s[i..<vs]
                if s[i] & 0x20 != 0 { guard let inner = walk(s[vs..<ve]) else { return nil }; out += inner } else { out += filler(Array(s[vs..<ve])) }
                i = ve
            }
            return out
        }
        guard d.count > 2, d.first != 0x00, let out = walk(d[...]), out.count == d.count else { return nil }
        return out
    }

    /// Filler with the same byte length that still decodes the same way: digits stay digits,
    /// UTF-8 and UTF-16 text stays valid text, binary becomes zeros.
    /// Values that are the same on every card and that the reader checks (issuer names).
    static let publicValues: Set<String> = ["Републички фонд за здравствено осигурање"]

    static func filler(_ v: [UInt8]) -> [UInt8] {
        if v.count <= 2 { return v }   // codes (sex "M", "01") identify no one and the reader maps them
        let bom = v.starts(with: [0xFF, 0xFE])
        let text16 = String(data: Data(bom ? Array(v.dropFirst(2)) : v), encoding: .utf16LittleEndian)
        if let t = text16, publicValues.contains(t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))) { return v }
        if let t = String(bytes: v, encoding: .utf8), publicValues.contains(t) { return v }
        let looks16 = v.count >= 2 && v.count % 2 == 0 && stride(from: 1, to: v.count, by: 2).allSatisfy { [0x00, 0x04].contains(v[$0]) }
        if bom || looks16 {   // UTF-16LE
            var out: [UInt8] = bom ? [0xFF, 0xFE] : []
            var i = bom ? 2 : 0
            while i + 1 < v.count {
                let isDigit = v[i + 1] == 0 && (0x30...0x39).contains(v[i])
                out += isDigit ? [0x31, 0x00] : (v[i + 1] == 0 && v[i] == 0x20 ? [0x20, 0x00] : [0x16, 0x04])   // "1", " ", "Ж"
                i += 2
            }
            return out + v[i...]
        }
        if let s = String(bytes: v, encoding: .utf8), !s.unicodeScalars.contains(where: { $0.value < 0x20 && $0 != "\n" }) {
            let out = s.unicodeScalars.map { c -> String in
                if c.properties.numericType != nil && c.isASCII { return "1" }
                if c == " " || c == "." || c == "-" || c == "/" || c == "," { return String(c) }
                switch String(c).utf8.count { case 1: return "X"; case 2: return "Ж"; case 3: return "€"; default: return "\u{1F600}" }
            }.joined()
            return Array(out.utf8)
        }
        return [UInt8](repeating: 0, count: v.count)
    }

    // MARK: Command line

    /// --dump [--full]: capture the card in the reader and save it encrypted.
    static func run(full: Bool) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let (card, atr, name) = try await CardSession.open()
                defer { card.endSession() }
                print("čitač:", name, "| ATR:", Hex.s(atr))
                print("Samo čitanje: PIN se ne šalje i ništa se ne upisuje na karticu.", full ? "Pun snimak traje 20 do 60 minuta." : "Brz snimak traje par minuta.")
                let dump = await capture(SmartCardIO(card: card, atr: atr), reader: name, full: full) { print("•", $0) }
                let url = try save(dump)
                let count = dump.files.values.reduce(0) { $0 + $1.count }
                print("aplikacije:", dump.apps.count, "| fajlovi:", count, "| prepoznata:", dump.document ?? "ne", "| trajanje:", dump.seconds, "s")
                for (app, files) in dump.files.sorted(by: { $0.key < $1.key }) {
                    print(" ", app)
                    for (fid, f) in files.sorted(by: { $0.key < $1.key }) {
                        print("    \(fid): \(Hex.b(f.data).count) B" + (f.records.isEmpty ? "" : ", zapisa \(f.records.count)") + (f.note.map { ", \($0)" } ?? ""))
                    }
                }
                print("SNIMAK:", url.path)
                exit(0)
            } catch { print("ERROR:", error.localizedDescription); exit(1) }
        }
        sem.wait()
    }

    /// --dump-replay file: reads a saved dump as if it were in the reader (masked output).
    static func replay(_ path: String) {
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                let dump = try load(URL(fileURLWithPath: path))
                let d = try await CardReader(io: DumpCard(dump)).read()
                Probe.printDocument(d)
                exit(0)
            } catch { print("ERROR:", error.localizedDescription); exit(1) }
        }
        sem.wait()
    }

    /// --dump-anon in out: anonymized plain JSON, safe for tests in the repo.
    static func anonymizeFile(_ input: String, _ output: String) {
        do {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(anonymize(try load(URL(fileURLWithPath: input)))).write(to: URL(fileURLWithPath: output))
            print("ANONIMNO:", output); exit(0)
        } catch { print("ERROR:", error.localizedDescription); exit(1) }
    }
}

/// A saved dump answering like the card: SELECT by AID or file id, READ BINARY, READ RECORD.
final class DumpCard: CardIO {
    let dump: CardDump
    var atr: [UInt8] { Hex.b(dump.atr) }
    private var app = "MF", fid: String?, pending: [UInt8] = []
    init(_ dump: CardDump) { self.dump = dump }

    private func file(_ f: String?) -> CardDump.File? {
        guard let f else { return nil }
        return dump.files[app]?[f] ?? dump.files["MF"]?[f]
    }

    func transmit(_ a: [UInt8]) async throws -> [UInt8] {
        guard a.count >= 4 else { return [0x67, 0x00] }
        // FCI comes back inline when the command has Le, otherwise only 9000
        let hasLe = a.count > 4 && a.count > 5 + Int(a[4])
        let le = { (fci: [UInt8]) -> [UInt8] in hasLe ? fci + [0x90, 0x00] : [0x90, 0x00] }
        switch a[1] {
        case 0xA4:
            guard a.count >= 5 else { return [0x67, 0x00] }
            let name = Hex.s(Array(a[5..<min(a.count, 5 + Int(a[4]))]))
            if a[2] == 0x04 {
                // exact AID, or the first one starting with it (right-truncated select)
                guard let key = dump.apps[name] != nil ? name : dump.apps.keys.sorted().first(where: { $0.hasPrefix(name) }) else { return [0x6A, 0x82] }
                app = key; fid = nil
                return le(Hex.b(dump.apps[key] ?? ""))
            }
            if name == "3F00" { app = "MF"; fid = nil; return [0x90, 0x00] }
            guard let f = file(name) else { return [0x6A, 0x82] }
            fid = name
            return le(Hex.b(f.fcp))
        case 0xC0:
            defer { pending = [] }
            return pending + [0x90, 0x00]
        case 0xB0:
            guard let f = file(fid) else { return [0x69, 0x86] }
            if f.note == "protected" { return [0x69, 0x82] }
            let d = Hex.b(f.data), off = Int(a[2]) << 8 | Int(a[3]), n = a.count > 4 ? (a[4] == 0 ? 256 : Int(a[4])) : 256
            guard off <= d.count else { return [0x6B, 0x00] }
            return Array(d[off..<min(off + n, d.count)]) + [0x90, 0x00]
        case 0xB2:
            guard let f = file(fid), Int(a[2]) >= 1, Int(a[2]) <= f.records.count else { return [0x6A, 0x83] }
            return Hex.b(f.records[Int(a[2]) - 1]) + [0x90, 0x00]
        default:
            return [0x6D, 0x00]
        }
    }
}

/// Opens the first reader's card for the command-line tools (--probe, --dump).
enum CardSession {
    static func open() async throws -> (TKSmartCard, [UInt8], String) {
        guard let mgr = TKSmartCardSlotManager.default else { throw AppError("Nema pristupa čitaču (potreban je entitlement com.apple.security.smartcard).") }
        for _ in 0..<30 where mgr.slotNames.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        guard let name = mgr.slotNames.first else { throw AppError("Čitač nije pronađen za 3 s.") }
        guard let slot = await mgr.getSlot(withName: name), let card = slot.makeSmartCard() else { throw AppError("Kartica nije u čitaču.") }
        guard try await card.beginSession() else { throw AppError("Kartica je zauzeta (pokušajte `pkill -f CitacToken.appex`).") }
        return (card, [UInt8](slot.atr?.bytes ?? Data()), name)
    }
}
