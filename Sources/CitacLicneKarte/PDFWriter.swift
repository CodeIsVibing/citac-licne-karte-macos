import AppKit

/// Minimal PDF object model: enough to read the catalog and the first and last page, and to write an
/// incremental update that adds a signature field (invisible, or a stamp). Streams are never rewritten.
indirect enum PDFValue: Equatable {
    case raw(String)            // number, boolean, null, string literal or hex string, kept verbatim
    case name(String)           // without the leading slash
    case ref(Int, Int)
    case array([PDFValue])
    case dict([(String, PDFValue)])

    static func == (a: PDFValue, b: PDFValue) -> Bool { a.serialized == b.serialized }

    var serialized: String {
        switch self {
        case .raw(let s): return s
        case .name(let n): return "/" + n
        case .ref(let n, let g): return "\(n) \(g) R"
        case .array(let a): return "[" + a.map(\.serialized).joined(separator: " ") + "]"
        case .dict(let d): return "<<" + d.map { "/\($0.0) \($0.1.serialized)" }.joined(separator: " ") + ">>"
        }
    }

    subscript(key: String) -> PDFValue? {
        if case .dict(let d) = self { return d.first { $0.0 == key }?.1 }
        return nil
    }

    func setting(_ key: String, _ value: PDFValue) -> PDFValue {
        guard case .dict(var d) = self else { return self }
        if let i = d.firstIndex(where: { $0.0 == key }) { d[i].1 = value } else { d.append((key, value)) }
        return .dict(d)
    }

    var int: Int? { if case .raw(let s) = self { return Int(s) }; return nil }
    var refValue: (Int, Int)? { if case .ref(let n, let g) = self { return (n, g) }; return nil }
}

enum PDFError: LocalizedError {
    case malformed(String), encrypted, unsupported(String)
    var errorDescription: String? {
        switch self {
        case .malformed(let w): return "PDF nije ispravan (\(w))."
        case .encrypted: return "PDF je zaštićen lozinkom i ne može da se potpiše."
        case .unsupported(let w): return "Ovaj PDF ne može da se potpiše: \(w)."
        }
    }
}

// MARK: - Lexer and parser

struct PDFParser {
    let b: [UInt8]
    var i: Int

    init(_ bytes: [UInt8], at i: Int = 0) { b = bytes; self.i = i }

    static func isWS(_ c: UInt8) -> Bool { c == 0 || c == 9 || c == 10 || c == 12 || c == 13 || c == 32 }
    static func isDelim(_ c: UInt8) -> Bool { "()<>[]{}/%".utf8.contains(c) }

    mutating func skipWS() {
        while i < b.count {
            if Self.isWS(b[i]) { i += 1 }
            else if b[i] == UInt8(ascii: "%") { while i < b.count, b[i] != 10, b[i] != 13 { i += 1 } }
            else { break }
        }
    }

    mutating func word() -> String {
        let s = i
        while i < b.count, !Self.isWS(b[i]), !Self.isDelim(b[i]) { i += 1 }
        return String(decoding: b[s..<i], as: UTF8.self)
    }

    /// Parses one value. "n g R" is recognized by looking ahead after a number.
    mutating func value() throws -> PDFValue {
        skipWS()
        guard i < b.count else { throw PDFError.malformed("kraj fajla") }
        switch b[i] {
        case UInt8(ascii: "/"):
            i += 1
            return .name(word())
        case UInt8(ascii: "["):
            i += 1
            var a: [PDFValue] = []
            while true {
                skipWS()
                guard i < b.count else { throw PDFError.malformed("niz") }
                if b[i] == UInt8(ascii: "]") { i += 1; return .array(a) }
                a.append(try value())
            }
        case UInt8(ascii: "<") where i + 1 < b.count && b[i + 1] == UInt8(ascii: "<"):
            i += 2
            var d: [(String, PDFValue)] = []
            while true {
                skipWS()
                guard i + 1 < b.count else { throw PDFError.malformed("rečnik") }
                if b[i] == UInt8(ascii: ">"), b[i + 1] == UInt8(ascii: ">") { i += 2; return .dict(d) }
                guard case .name(let k) = try value() else { throw PDFError.malformed("ključ rečnika") }
                d.append((k, try value()))
            }
        case UInt8(ascii: "<"):
            let s = i
            while i < b.count, b[i] != UInt8(ascii: ">") { i += 1 }
            i += 1
            return .raw(String(decoding: b[s..<min(i, b.count)], as: UTF8.self))
        case UInt8(ascii: "("):
            let s = i
            var depth = 0
            while i < b.count {
                let c = b[i]
                if c == UInt8(ascii: "\\") { i += 2; continue }
                if c == UInt8(ascii: "(") { depth += 1 }
                if c == UInt8(ascii: ")") { depth -= 1; if depth == 0 { i += 1; break } }
                i += 1
            }
            // Literal strings may hold any bytes; keep them as Latin-1 so they round-trip unchanged.
            return .raw(String(b[s..<min(i, b.count)].map { Character(Unicode.Scalar($0)) }))
        default:
            let w = word()
            if w.isEmpty { throw PDFError.malformed("neočekivan znak") }
            if let n = Int(w) {
                let save = i
                skipWS()
                let w2 = word()
                if let g = Int(w2) {
                    skipWS()
                    if i < b.count, b[i] == UInt8(ascii: "R"), i + 1 >= b.count || Self.isWS(b[i + 1]) || Self.isDelim(b[i + 1]) {
                        i += 1
                        return .ref(n, g)
                    }
                }
                i = save
            }
            return .raw(w)
        }
    }
}

// MARK: - Document (xref tables, xref streams, object streams)

struct PDFDocumentFile {
    enum Loc { case offset(Int), compressed(stream: Int, index: Int) }

    let bytes: [UInt8]
    let trailer: PDFValue
    let lastXref: Int
    let usesXrefStream: Bool
    let size: Int
    private var locs: [Int: Loc] = [:]

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        guard let sx = Self.lastStartxref(bytes) else { throw PDFError.malformed("startxref") }
        lastXref = sx
        var map: [Int: Loc] = [:]
        var first: PDFValue?
        var firstIsStream = false
        var next: Int? = sx
        var seen = Set<Int>()
        while let off = next, !seen.contains(off), off < bytes.count {
            seen.insert(off)
            let (t, isStream) = try Self.readXref(bytes, at: off, into: &map)
            if first == nil { first = t; firstIsStream = isStream }
            // Hybrid files: the classic trailer points to an xref stream with the compressed objects.
            if !isStream, let xs = t["XRefStm"]?.int, !seen.contains(xs) {
                seen.insert(xs)
                _ = try? Self.readXref(bytes, at: xs, into: &map)
            }
            next = t["Prev"]?.int
        }
        guard let tr = first else { throw PDFError.malformed("trailer") }
        if tr["Encrypt"] != nil { throw PDFError.encrypted }
        trailer = tr
        usesXrefStream = firstIsStream
        locs = map
        size = max(tr["Size"]?.int ?? 0, (map.keys.max() ?? 0) + 1)
    }

    static func lastStartxref(_ b: [UInt8]) -> Int? {
        let key = Array("startxref".utf8)
        var i = b.count - key.count
        let stop = max(0, b.count - 4096)
        while i >= stop {
            if Array(b[i..<i + key.count]) == key {
                var p = PDFParser(b, at: i + key.count)
                p.skipWS()
                return Int(p.word())
            }
            i -= 1
        }
        return nil
    }

    /// Reads one xref section (table or stream) and fills entries not yet known (newer sections win).
    static func readXref(_ b: [UInt8], at off: Int, into map: inout [Int: Loc]) throws -> (PDFValue, Bool) {
        var p = PDFParser(b, at: off)
        p.skipWS()
        if p.i + 4 <= b.count, Array(b[p.i..<p.i + 4]) == Array("xref".utf8) {
            p.i += 4
            while true {
                p.skipWS()
                let save = p.i
                let w = p.word()
                if w == "trailer" { break }
                guard let start = Int(w) else { p.i = save; throw PDFError.malformed("xref tabela") }
                p.skipWS()
                guard let count = Int(p.word()) else { throw PDFError.malformed("xref tabela") }
                for k in 0..<count {
                    p.skipWS()
                    let o = Int(p.word()) ?? 0
                    p.skipWS(); _ = p.word()
                    p.skipWS()
                    let kind = p.word()
                    if kind == "n", map[start + k] == nil { map[start + k] = .offset(o) }
                    else if kind == "f", map[start + k] == nil, start + k != 0 { map[start + k] = .offset(-1) }
                }
            }
            return (try p.value(), false)
        }
        // xref stream: "n g obj << ... >> stream ... endstream"
        let (dict, data) = try readStreamObject(b, at: off)
        guard dict["Type"] == .name("XRef"), case .array(let w)? = dict["W"] else { throw PDFError.malformed("xref stream") }
        let widths = w.compactMap(\.int)
        guard widths.count == 3 else { throw PDFError.malformed("xref /W") }
        let rowLen = widths.reduce(0, +)
        let sz = dict["Size"]?.int ?? 0
        var index: [Int] = [0, sz]
        if case .array(let ix)? = dict["Index"] { index = ix.compactMap(\.int) }
        var row = 0
        func field(_ r: Int, _ f: Int) -> Int {
            let start = r * rowLen + widths[0..<f].reduce(0, +)
            var v = 0
            for k in 0..<widths[f] { v = v << 8 | Int(data[start + k]) }
            return v
        }
        for pair in stride(from: 0, to: index.count - 1, by: 2) {
            for k in 0..<index[pair + 1] {
                guard (row + 1) * rowLen <= data.count else { break }
                let num = index[pair] + k
                let type = widths[0] == 0 ? 1 : field(row, 0)
                if map[num] == nil {
                    if type == 1 { map[num] = .offset(field(row, 1)) }
                    else if type == 2 { map[num] = .compressed(stream: field(row, 1), index: field(row, 2)) }
                    else if num != 0 { map[num] = .offset(-1) }
                }
                row += 1
            }
        }
        return (dict, true)
    }

    /// Parses "n g obj <<dict>> stream ... endstream" and returns the dict and the decoded stream data.
    static func readStreamObject(_ b: [UInt8], at off: Int) throws -> (PDFValue, [UInt8]) {
        var p = PDFParser(b, at: off)
        p.skipWS(); _ = p.word(); p.skipWS(); _ = p.word(); p.skipWS()
        guard p.word() == "obj" else { throw PDFError.malformed("obj") }
        let dict = try p.value()
        p.skipWS()
        guard p.word() == "stream" else { throw PDFError.malformed("stream") }
        if p.i < b.count, b[p.i] == 13 { p.i += 1 }
        if p.i < b.count, b[p.i] == 10 { p.i += 1 }
        guard let len = dict["Length"]?.int, p.i + len <= b.count else { throw PDFError.unsupported("dužina strima nije upisana direktno") }
        let raw = Array(b[p.i..<p.i + len])
        return (dict, try decode(raw, dict))
    }

    static func decode(_ raw: [UInt8], _ dict: PDFValue) throws -> [UInt8] {
        var filters: [String] = []
        if case .name(let f)? = dict["Filter"] { filters = [f] }
        if case .array(let a)? = dict["Filter"] { filters = a.compactMap { if case .name(let n) = $0 { return n }; return nil } }
        var out = raw
        for f in filters {
            guard f == "FlateDecode", out.count > 2 else { throw PDFError.unsupported("filter \(f)") }
            // Apple's .zlib is raw DEFLATE: skip the 2-byte zlib header.
            guard let d = try? (Data(out[2...]) as NSData).decompressed(using: .zlib) as Data else { throw PDFError.malformed("Flate") }
            out = [UInt8](d)
        }
        // PNG predictors (xref streams use Up with /Columns = row width)
        var parms = dict["DecodeParms"]
        if case .array(let a)? = parms { parms = a.first }
        if let pred = parms?["Predictor"]?.int, pred >= 10 {
            let cols = parms?["Columns"]?.int ?? 1
            var res: [UInt8] = [], prev = [UInt8](repeating: 0, count: cols), k = 0
            while k + cols < out.count + 1, k < out.count {
                let type = out[k]
                var line = Array(out[(k + 1)..<min(k + 1 + cols, out.count)])
                if line.count < cols { break }
                for x in 0..<cols {
                    let left: Int = x > 0 ? Int(line[x - 1]) : 0, up = Int(prev[x]), ul: Int = x > 0 ? Int(prev[x - 1]) : 0
                    let add: Int
                    switch type {
                    case 1: add = left
                    case 2: add = up
                    case 3: add = (left + up) / 2
                    case 4:
                        let pp = left + up - ul, pa = abs(pp - left), pb = abs(pp - up), pc = abs(pp - ul)
                        add = pa <= pb && pa <= pc ? left : pb <= pc ? up : ul
                    default: add = 0
                    }
                    line[x] = UInt8((Int(line[x]) + add) & 0xFF)
                }
                res += line; prev = line; k += cols + 1
            }
            out = res
        }
        return out
    }

    /// The object's value (streams are not needed here: catalog, pages, AcroForm and arrays are plain).
    func object(_ num: Int) throws -> PDFValue {
        switch locs[num] {
        case .offset(let o)? where o >= 0:
            var p = PDFParser(bytes, at: o)
            p.skipWS(); _ = p.word(); p.skipWS(); _ = p.word(); p.skipWS()
            guard p.word() == "obj" else { throw PDFError.malformed("objekat \(num)") }
            return try p.value()
        case .compressed(let s, let idx)?:
            guard case .offset(let so)? = locs[s] else { throw PDFError.malformed("strim objekata") }
            let (dict, data) = try Self.readStreamObject(bytes, at: so)
            guard let n = dict["N"]?.int, let first = dict["First"]?.int else { throw PDFError.malformed("strim objekata") }
            var hp = PDFParser(data)
            var offsets: [(Int, Int)] = []
            for _ in 0..<n {
                hp.skipWS(); let on = Int(hp.word()) ?? -1
                hp.skipWS(); let oo = Int(hp.word()) ?? 0
                offsets.append((on, oo))
            }
            guard idx < offsets.count, offsets[idx].0 == num else { throw PDFError.malformed("strim objekata") }
            var vp = PDFParser(data, at: first + offsets[idx].1)
            return try vp.value()
        default:
            throw PDFError.malformed("nema objekta \(num)")
        }
    }

    func resolve(_ v: PDFValue?) throws -> PDFValue? {
        if let (n, _) = v?.refValue { return try object(n) }
        return v
    }

    /// Object number of the first page (follows /Kids from the root /Pages node).
    func firstPage() throws -> Int {
        guard let root = trailer["Root"]?.refValue else { throw PDFError.malformed("/Root") }
        var node = try object(root.0)["Pages"]?.refValue
        for _ in 0..<32 {
            guard let (n, _) = node else { break }
            let obj = try object(n)
            if obj["Type"] == .name("Page") { return n }
            guard case .array(let kids)? = try resolve(obj["Kids"]), let k = kids.first?.refValue else { break }
            node = k
        }
        throw PDFError.malformed("prva strana")
    }

    /// Object number of the last page (follows the last /Kids entry).
    func lastPage() throws -> Int {
        guard let root = trailer["Root"]?.refValue else { throw PDFError.malformed("/Root") }
        var node = try object(root.0)["Pages"]?.refValue
        for _ in 0..<32 {
            guard let (n, _) = node else { break }
            let obj = try object(n)
            if obj["Type"] == .name("Page") { return n }
            guard case .array(let kids)? = try resolve(obj["Kids"]), let k = kids.last?.refValue else { break }
            node = k
        }
        throw PDFError.malformed("poslednja strana")
    }

    /// Visible area of a page: /CropBox, else /MediaBox, inherited from parent nodes.
    func pageBox(_ num: Int) throws -> CGRect {
        var node: PDFValue? = try object(num)
        for _ in 0..<32 {
            guard let n = node else { break }
            if case .array(let a)? = try resolve(n["CropBox"] ?? n["MediaBox"]), a.count == 4 {
                let v = a.compactMap { Double($0.serialized) }
                if v.count == 4 { return CGRect(x: min(v[0], v[2]), y: min(v[1], v[3]), width: abs(v[2] - v[0]), height: abs(v[3] - v[1])) }
            }
            node = try resolve(n["Parent"])
        }
        return CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
    }
}

// MARK: - Visible signature stamp

/// The image drawn on the page for a visible signature: a light box with up to four lines
/// (who signed, when, what kind of signature). Rendered as an image so Cyrillic and Serbian
/// Latin letters need no embedded font. Size in points; the image is 3x for sharp print.
enum SignatureStamp {
    static let size = CGSize(width: 220, height: 62)
    static let scale = 3

    /// The four lines of the stamp, in the script chosen in the app.
    static func lines(name: String, qualified: Bool, date: Date = Date()) -> [String] {
        [t("Elektronski potpisao"), t(name), t("Datum: \(VerifyView.time(date))"),
         t(qualified ? "Kvalifikovani elektronski potpis" : "Elektronski potpis")]
    }

    /// RGB and alpha planes, zlib-compressed for /FlateDecode.
    static func render(_ lines: [String]) -> (rgb: [UInt8], alpha: [UInt8], width: Int, height: Int)? {
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let box = CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil)); ctx.fillPath()
        ctx.setStrokeColor(CGColor(red: 0.16, green: 0.38, blue: 0.68, alpha: 1)); ctx.setLineWidth(0.8)
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil)); ctx.strokePath()
        ctx.setFillColor(CGColor(red: 0.16, green: 0.38, blue: 0.68, alpha: 1))
        ctx.fill(CGRect(x: 6, y: 8, width: 2.5, height: size.height - 16))
        let styles: [(CGFloat, NSFont.Weight, CGFloat)] = [(7.5, .medium, 0.45), (10.5, .semibold, 0.05), (7.5, .regular, 0.3), (7.5, .regular, 0.3)]
        var y = size.height - 15
        for (i, line) in lines.prefix(4).enumerated() {
            let st = styles[i]
            let text = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: st.0, weight: st.1),
                .foregroundColor: NSColor(white: st.2, alpha: 1),
            ])
            let ctLine = CTLineCreateWithAttributedString(text)
            ctx.textPosition = CGPoint(x: 15, y: y)
            CTLineDraw(ctLine, ctx)
            y -= i == 0 ? 13 : 11.5
        }
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var rgb = [UInt8](repeating: 0, count: w * h * 3), alpha = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            let a = Int(px[i * 4 + 3])
            alpha[i] = UInt8(a)
            for c in 0..<3 { rgb[i * 3 + c] = a == 0 ? 255 : UInt8(min(255, Int(px[i * 4 + c]) * 255 / a)) }
        }
        return (zlib(rgb), zlib(alpha), w, h)
    }

    /// zlib stream (RFC 1950): Apple's .zlib output is raw DEFLATE, so header and Adler-32 are added here.
    static func zlib(_ bytes: [UInt8]) -> [UInt8] {
        let raw = [UInt8]((try? (Data(bytes) as NSData).compressed(using: .zlib) as Data) ?? Data())
        var a: UInt32 = 1, b: UInt32 = 0
        for x in bytes { a = (a + UInt32(x)) % 65521; b = (b + a) % 65521 }
        let adler = b << 16 | a
        return [0x78, 0x9C] + raw + [UInt8(adler >> 24), UInt8(adler >> 16 & 0xFF), UInt8(adler >> 8 & 0xFF), UInt8(adler & 0xFF)]
    }
}

// MARK: - Incremental update with a signature placeholder

/// Appends an invisible signature field with a /Contents placeholder, then lets the caller
/// fill the CMS after hashing the /ByteRange. Earlier signatures stay valid.
struct PDFSignaturePlaceholder {
    static let contentsBytes = 32768   // room for the CMS (certificate chain, signature and timestamp token)

    let output: Data
    let byteRange: [Int]   // [0, b, c, d]

    /// The bytes covered by the signature.
    var signedData: Data {
        output.subdata(in: 0..<byteRange[1]) + output.subdata(in: byteRange[2]..<byteRange[2] + byteRange[3])
    }

    /// `stamp`: lines for a visible signature in the bottom right corner of the last page;
    /// nil keeps the signature invisible (first page, empty rectangle).
    static func prepare(_ original: Data, name: String, reason: String?, location: String?, date: Date = Date(),
                        stamp: [String]? = nil) throws -> PDFSignaturePlaceholder {
        let doc = try PDFDocumentFile(original)
        guard let rootRef = doc.trailer["Root"]?.refValue else { throw PDFError.malformed("/Root") }
        var catalog = try doc.object(rootRef.0)
        // Certification (DocMDP): level 1 forbids any change, 2 and 3 allow new signatures.
        // A document without signatures is certified by this first signature at level 2:
        // its content can no longer change, only further signatures can be added.
        let mdp = try doc.resolve(try doc.resolve(catalog["Perms"])?["DocMDP"])
        if let mdp, Self.docMDPLevel(mdp, doc) == 1 {
            throw PDFError.unsupported("dokument je overen tako da ne dozvoljava nove potpise")
        }
        let certify = mdp == nil && PDFSignatureCheck.byteRanges(original).isEmpty
        let pageNum = stamp == nil ? try doc.firstPage() : try doc.lastPage()
        var page = try doc.object(pageNum)

        var next = doc.size
        let sigNum = next; next += 1
        let fieldNum = next; next += 1
        var objects: [(Int, [UInt8])] = []
        func add(_ n: Int, _ body: String) { objects.append((n, latin1(body))) }

        // Widget + field (merged): invisible on the first page, or a stamp on the last page
        var widget: [(String, PDFValue)] = [
            ("Type", .name("Annot")), ("Subtype", .name("Widget")), ("FT", .name("Sig")),
            ("T", .raw(literal("Potpis \(Int(date.timeIntervalSince1970))"))), ("V", .ref(sigNum, 0)),
            ("F", .raw("132")), ("Rect", .raw("[0 0 0 0]")), ("P", .ref(pageNum, 0)),
        ]
        if let stamp, let img = SignatureStamp.render(stamp) {
            // ponytail: ignores /Rotate; a landscape-rotated last page gets the stamp in its unrotated corner
            let box = try doc.pageBox(pageNum), sz = SignatureStamp.size
            let x1 = box.maxX - 36 - sz.width, y1 = box.minY + 30
            let rect = String(format: "[%.2f %.2f %.2f %.2f]", x1, y1, x1 + sz.width, y1 + sz.height)
            let imgNum = next, maskNum = next + 1, apNum = next + 2; next += 3
            func image(_ cs: String, _ data: [UInt8], smask: Int?) -> [UInt8] {
                var d = "<</Type /XObject /Subtype /Image /Width \(img.width) /Height \(img.height) /ColorSpace /\(cs) /BitsPerComponent 8 /Filter /FlateDecode"
                if let smask { d += " /SMask \(smask) 0 R" }
                d += " /Length \(data.count)>>\nstream\n"
                return latin1(d) + data + latin1("\nendstream")
            }
            objects.append((imgNum, image("DeviceRGB", img.rgb, smask: maskNum)))
            objects.append((maskNum, image("DeviceGray", img.alpha, smask: nil)))
            let draw = String(format: "q %.2f 0 0 %.2f 0 0 cm /Im0 Do Q", sz.width, sz.height)
            add(apNum, "<</Type /XObject /Subtype /Form /BBox [0 0 \(Int(sz.width)) \(Int(sz.height))] /Resources <</XObject <</Im0 \(imgNum) 0 R>>>> /Length \(draw.utf8.count)>>\nstream\n\(draw)\nendstream")
            widget = widget.map { k, v in
                k == "F" ? (k, .raw("4")) : k == "Rect" ? (k, .raw(rect)) : (k, v)
            } + [("AP", .dict([("N", .ref(apNum, 0))]))]
        }
        add(fieldNum, PDFValue.dict(widget).serialized)

        // Page /Annots: inline array or a separate array object
        switch page["Annots"] {
        case .ref(let an, _)?:
            guard case .array(let a) = try doc.object(an) else { throw PDFError.malformed("/Annots") }
            add(an, PDFValue.array(a + [.ref(fieldNum, 0)]).serialized)
        case .array(let a)?:
            page = page.setting("Annots", .array(a + [.ref(fieldNum, 0)]))
            add(pageNum, page.serialized)
        default:
            page = page.setting("Annots", .array([.ref(fieldNum, 0)]))
            add(pageNum, page.serialized)
        }

        // AcroForm: inline dict or a separate object; /Fields may be its own array object
        func updatedForm(_ form: PDFValue) throws -> PDFValue {
            var f = form.setting("SigFlags", .raw("3"))
            switch f["Fields"] {
            case .ref(let fn, _)?:
                guard case .array(let a) = try doc.object(fn) else { throw PDFError.malformed("/Fields") }
                add(fn, PDFValue.array(a + [.ref(fieldNum, 0)]).serialized)
            case .array(let a)?:
                f = f.setting("Fields", .array(a + [.ref(fieldNum, 0)]))
            default:
                f = f.setting("Fields", .array([.ref(fieldNum, 0)]))
            }
            return f
        }
        var catalogChanged = false
        switch catalog["AcroForm"] {
        case .ref(let fn, _)?:
            add(fn, try updatedForm(try doc.object(fn)).serialized)
        case .some(let inline):
            catalog = catalog.setting("AcroForm", try updatedForm(inline)); catalogChanged = true
        case nil:
            catalog = catalog.setting("AcroForm", try updatedForm(.dict([]))); catalogChanged = true
        }
        if certify { catalog = catalog.setting("Perms", .dict([("DocMDP", .ref(sigNum, 0))])); catalogChanged = true }
        if catalogChanged { add(rootRef.0, catalog.serialized) }

        // Signature dictionary with fixed-width placeholders
        let brPlaceholder = "[0 0000000000 0000000000 0000000000]"
        let contents = "<" + String(repeating: "0", count: contentsBytes * 2) + ">"
        var sig = "<</Type /Sig /Filter /Adobe.PPKLite /SubFilter /ETSI.CAdES.detached /ByteRange \(brPlaceholder) /Contents \(contents)"
        sig += " /M \(literal(pdfDate(date))) /Name \(literal(name))"
        if let reason, !reason.isEmpty { sig += " /Reason \(literal(reason))" }
        if let location { sig += " /Location \(literal(location))" }
        if certify {
            sig += " /Reference [<</Type /SigRef /TransformMethod /DocMDP /TransformParams <</Type /TransformParams /P 2 /V /1.2>>>>]"
        }
        sig += ">>"
        add(sigNum, sig)

        // Write the update
        var out = [UInt8](original)
        if out.last != 10 { out.append(10) }
        var offsets: [(Int, Int)] = []
        for (n, body) in objects.sorted(by: { $0.0 < $1.0 }) {
            offsets.append((n, out.count))
            out += Array("\(n) 0 obj\n".utf8) + body + Array("\nendobj\n".utf8)
        }
        let size = max(doc.size, next)
        var trailerItems: [(String, PDFValue)] = [("Size", .raw("\(size)")), ("Root", .ref(rootRef.0, rootRef.1)), ("Prev", .raw("\(doc.lastXref)"))]
        if let info = doc.trailer["Info"] { trailerItems.append(("Info", info)) }
        if let id = doc.trailer["ID"] { trailerItems.append(("ID", id)) }

        let xrefOffset = out.count
        if doc.usesXrefStream {
            // Uncompressed xref stream, /W [1 4 2]; includes its own entry.
            let xsNum = size
            var entries = offsets + [(xsNum, xrefOffset)]
            entries.sort { $0.0 < $1.0 }
            var rows: [UInt8] = [], index: [String] = []
            var k = 0
            while k < entries.count {
                var run = 1
                while k + run < entries.count, entries[k + run].0 == entries[k].0 + run { run += 1 }
                index += ["\(entries[k].0)", "\(run)"]
                for e in entries[k..<k + run] {
                    rows += [1, UInt8(e.1 >> 24 & 0xFF), UInt8(e.1 >> 16 & 0xFF), UInt8(e.1 >> 8 & 0xFF), UInt8(e.1 & 0xFF), 0, 0]
                }
                k += run
            }
            var d = trailerItems
            d[0].1 = .raw("\(size + 1)")
            d += [("Type", .name("XRef")), ("W", .raw("[1 4 2]")), ("Index", .raw("[" + index.joined(separator: " ") + "]")), ("Length", .raw("\(rows.count)"))]
            out += Array("\(xsNum) 0 obj\n".utf8) + latin1(PDFValue.dict(d).serialized) + Array("\nstream\n".utf8) + rows + Array("\nendstream\nendobj\n".utf8)
        } else {
            out += Array("xref\n".utf8)
            var k = 0
            let sorted = offsets.sorted { $0.0 < $1.0 }
            while k < sorted.count {
                var run = 1
                while k + run < sorted.count, sorted[k + run].0 == sorted[k].0 + run { run += 1 }
                out += Array("\(sorted[k].0) \(run)\n".utf8)
                for e in sorted[k..<k + run] { out += Array(String(format: "%010d 00000 n \n", e.1).utf8) }
                k += run
            }
            out += Array("trailer\n".utf8) + latin1(PDFValue.dict(trailerItems).serialized) + Array("\n".utf8)
        }
        out += Array("startxref\n\(xrefOffset)\n%%EOF\n".utf8)

        // Patch /ByteRange around the /Contents hex string
        let data = Data(out)
        guard let sigStart = data.range(of: Data("\(sigNum) 0 obj\n".utf8), options: .backwards)?.upperBound,
              let cRange = data.range(of: Data("/Contents <".utf8), in: sigStart..<data.count),
              let brRange = data.range(of: Data(brPlaceholder.utf8), in: sigStart..<data.count) else {
            throw PDFError.malformed("potpis")
        }
        let b = cRange.upperBound - 1                  // offset of "<"
        let c = b + contentsBytes * 2 + 2              // just after ">"
        let br = String(format: "[0 %010d %010d %010d]", b, c, data.count - c)
        var patched = data
        patched.replaceSubrange(brRange, with: Data(br.utf8))
        return PDFSignaturePlaceholder(output: patched, byteRange: [0, b, c, data.count - c])
    }

    /// P of the certification signature's DocMDP transform (2 when not stated).
    static func docMDPLevel(_ sig: PDFValue, _ doc: PDFDocumentFile) -> Int {
        guard case .array(let refs)? = try? doc.resolve(sig["Reference"]) else { return 2 }
        for r in refs {
            let ref = (try? doc.resolve(r)) ?? r
            if ref["TransformMethod"] == .name("DocMDP") {
                return (try? doc.resolve(ref["TransformParams"]))??["P"]?.int ?? 2
            }
        }
        return 2
    }

    /// Writes the CMS (DER) into the /Contents placeholder.
    func filled(with cms: Data) throws -> Data {
        guard cms.count <= Self.contentsBytes else { throw PDFError.unsupported("potpis je veći od rezervisanog prostora") }
        let hex = cms.map { String(format: "%02x", $0) }.joined() + String(repeating: "0", count: (Self.contentsBytes - cms.count) * 2)
        var out = output
        out.replaceSubrange(byteRange[1] + 1..<byteRange[2] - 1, with: Data(hex.utf8))
        return out
    }

    // MARK: Helpers

    /// UTF-16BE text string with BOM, as a hex string (safe for any name, Cyrillic included).
    static func literal(_ s: String) -> String {
        if s.allSatisfy({ $0.isASCII && $0 != "(" && $0 != ")" && $0 != "\\" }) { return "(\(s))" }
        var bytes: [UInt8] = [0xFE, 0xFF]
        for u in s.utf16 { bytes += [UInt8(u >> 8), UInt8(u & 0xFF)] }
        return "<" + bytes.map { String(format: "%02X", $0) }.joined() + ">"
    }

    static func pdfDate(_ d: Date) -> String {
        let tz = TimeZone.current.secondsFromGMT(for: d)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: tz)
        f.dateFormat = "yyyyMMddHHmmss"
        let sign = tz >= 0 ? "+" : "-"
        return "D:" + f.string(from: d) + String(format: "%@%02d'%02d'", sign, abs(tz) / 3600, abs(tz) % 3600 / 60)
    }

    static func latin1(_ s: String) -> [UInt8] { s.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) } }
}
