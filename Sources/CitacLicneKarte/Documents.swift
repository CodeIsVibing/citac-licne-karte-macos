import Foundation
import Security

struct Field: Hashable, Codable {
    let label: String
    let value: String
}

struct FieldGroup: Hashable, Codable {
    let title: String
    let fields: [Field]
}

enum DocumentKind: String, Codable {
    case id = "Lična karta"
    case foreignerID = "Lična karta za strance"
    case residencePermit = "Dozvola za privremeni boravak i rad"
    case medical = "Zdravstvena knjižica"
    case vehicle = "Saobraćajna dozvola"
}

struct CardDocument: Identifiable, Hashable, Codable {
    var id = UUID()
    let kind: DocumentKind
    var readAt = Date()
    let givenName: String
    let surname: String
    let personalNumber: String
    let photo: Data?
    let expiry: String   // DD.MM.YYYY.
    let groups: [FieldGroup]
    /// Certificates on the chip (ID cards from 2014), read after the personal data.
    var certificates: [CertInfo]?

    /// The certificate for signing documents: the non-repudiation one when the card has it.
    var signingCertificate: CertInfo? {
        certificates?.first { $0.nonRepudiation == true && $0.qualified }
            ?? certificates?.first { $0.nonRepudiation == true } ?? certificates?.first
    }

    /// The certificate used for eUprava login (the one without non-repudiation, when there are two).
    var loginCertificate: CertInfo? {
        certificates?.first { !$0.signingOnly } ?? certificates?.first
    }

    /// Same card with the same data (photo and read time aside): one row in the read list.
    func sameData(as o: CardDocument) -> Bool {
        kind == o.kind && personalNumber == o.personalNumber && groups == o.groups
    }

    /// A value by a short label shared by forms and typing ("Ime", "JMBG", "Prebivalište"…);
    /// other labels are looked up as they appear on the card.
    func field(_ label: String) -> String {
        switch label {
        case "Prezime": surname
        case "Ime": givenName
        case "Ime i prezime": fullName
        case "JMBG": personalNumber
        case "Mesto rođenja": value("Mesto rođenja, opština i država")
        case "Prebivalište": value("Prebivalište", "Prebivalište i adresa stana")
        case "Državljanstvo": kind == .id ? "Republika Srbija" : value("Državljanstvo")
        case "Lični dokument": kind.rawValue
        case "Važi do": expiry
        case "Marka i model": kind == .vehicle ? surname : value(label)
        case "Vlasnik": [value("Ime"), value("Prezime ili naziv")].filter { !$0.isEmpty }.joined(separator: " ")
        case "Adresa vlasnika": value("Adresa")
        case "Korisnik": [value("Ime korisnika"), value("Prezime ili naziv korisnika")].filter { !$0.isEmpty }.joined(separator: " ")
        default: value(label)
        }
    }

    /// First non-empty value among the given field labels.
    func value(_ labels: String...) -> String {
        let fields = groups.flatMap(\.fields)
        for l in labels { if let v = fields.first(where: { $0.label == l })?.value, !v.isEmpty { return v } }
        return ""
    }

    /// Matches the search text against the name and every field (case and diacritics ignored).
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let latin = { (s: String) in s.applyingTransform(.toLatin, reverse: false) ?? s }
        return ([fullName, kind.rawValue] + groups.flatMap(\.fields).map(\.value))
            .contains { $0.range(of: q, options: opts) != nil || latin($0).range(of: q, options: opts) != nil }
    }

    var fullName: String { [givenName, surname].filter { !$0.isEmpty }.joined(separator: " ") }
    /// The name for t(): a vehicle's plate, make and model stay as written in either script.
    var shownName: String { kind == .vehicle ? verbatim(fullName) : fullName }

    /// Days until expiry, nil when the card has no usable date.
    var daysLeft: Int? {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy."
        guard let d = f.date(from: expiry) else { return nil }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day
    }

    var fileName: String {
        let base = [givenName, surname].joined(separator: " ").applyingTransform(.toLatin, reverse: false) ?? fullName
        return (base.folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: " ", with: "-").lowercased()) + "-" + (kind == .medical ? "zdravstvena" : kind == .vehicle ? "saobracajna" : "licna-karta")
    }
}

/// What the app shows about a chip certificate. The DER is kept for signing and verification.
struct CertInfo: Hashable, Codable {
    let subject: String
    let issuer: String
    let notAfter: Date
    let signingOnly: Bool   // key usage has non-repudiation only (qualified signing certificate)
    let qualified: Bool     // has the qcStatements extension
    /// Key usage includes non-repudiation (meant for signing). Optional: history saved by 2.10 lacks it.
    let nonRepudiation: Bool?
    let der: Data

    init?(der: Data) {
        guard let cert = SecCertificateCreateWithData(nil, der as CFData),
              let v = SecCertificateCopyValues(cert, [kSecOIDX509V1ValidityNotAfter, kSecOIDKeyUsage, kSecOIDX509V1IssuerName] as CFArray, nil) as? [String: Any],
              let na = (v[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any])?[kSecPropertyKeyValue as String] as? NSNumber
        else { return nil }
        self.der = der
        subject = SecCertificateCopySubjectSummary(cert) as String? ?? ""
        notAfter = Date(timeIntervalSinceReferenceDate: na.doubleValue)
        let bits = ((v[kSecOIDKeyUsage as String] as? [String: Any])?[kSecPropertyKeyValue as String] as? NSNumber)?.uint32Value ?? 0
        signingOnly = bits & 0x2 != 0 && bits & 0x1 == 0   // non-repudiation without digital signature
        nonRepudiation = bits & 0x2 != 0
        let parts = (v[kSecOIDX509V1IssuerName as String] as? [String: Any])?[kSecPropertyKeyValue as String] as? [[String: Any]] ?? []
        issuer = parts.first { ($0[kSecPropertyKeyLabel as String] as? String) == (kSecOIDCommonName as String) }?[kSecPropertyKeyValue as String] as? String ?? ""
        // id-pe-qcStatements, 1.3.6.1.5.5.7.1.3
        qualified = der.range(of: Data([0x06, 0x08, 0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x01, 0x03])) != nil
    }

    var daysLeft: Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: notAfter).day ?? 0
    }
    var expiryText: String { notAfter.formatted(Date.VerbatimFormatStyle(format: "\(day: .twoDigits).\(month: .twoDigits).\(year: .defaultDigits).", timeZone: .current, calendar: .current)) }
}

/// Joins non-empty parts with ", ".
private func join(_ parts: String...) -> String { parts.filter { !$0.isEmpty }.joined(separator: ", ") }

private func group(_ title: String, _ pairs: [(String, String)]) -> FieldGroup {
    FieldGroup(title: title, fields: pairs.filter { !$0.1.isEmpty }.map { Field(label: $0.0, value: $0.1) })
}

// MARK: - ID card

enum IDCard {
    static func make(document d: [Int: [UInt8]], personal p: [Int: [UInt8]], residence r: [Int: [UInt8]], photo: Data?) -> CardDocument {
        let s = TLV.string
        let type = s(d, 1547)
        let kind: DocumentKind = type == "IF" ? .foreignerID : type == "RP" ? .residencePermit : .id
        let foreigner = kind != .id

        var street = s(r, 1571)
        if !(s(r, 1572) + s(r, 1573) + s(r, 1574)).isEmpty {
            street += " " + s(r, 1572) + s(r, 1573)
            if !s(r, 1575).isEmpty { street += "/" + s(r, 1575) }
            if !s(r, 1578).isEmpty { street += "/" + s(r, 1578) }
        }
        let address = join(foreigner ? s(r, 1568) : "", s(r, 1570), s(r, 1569), street)
        let purpose = s(p, 1683).isEmpty ? s(p, 1582) : s(p, 1683)
        let expiry = formatCardDate(s(d, 1550))

        return CardDocument(
            kind: kind,
            givenName: s(p, 1560), surname: s(p, 1559), personalNumber: s(p, 1558),
            photo: photo, expiry: expiry,
            groups: [
                group(foreigner ? "Podaci o strancu" : "Podaci o građaninu", [
                    ("Prezime", s(p, 1559)),
                    ("Ime", s(p, 1560)),
                    ("Ime jednog roditelja", foreigner ? "" : s(p, 1561)),
                    ("Državljanstvo", foreigner ? s(p, 1583) : ""),
                    ("Datum rođenja", formatCardDate(s(p, 1566))),
                    ("Mesto rođenja, opština i država", kind == .foreignerID ? "" : join(s(p, 1563), s(p, 1564), s(p, 1565))),
                    (s(r, 1581) == "prebivalište" ? "Prebivalište" : "Prebivalište i adresa stana", address),
                    ("Datum promene adrese", formatCardDate(s(r, 1580))),
                    (foreigner ? "Evidencijski broj stranca" : "JMBG", s(p, 1558)),
                    ("Pol", s(p, 1562)),
                    ("Osnov boravka", foreigner ? purpose : ""),
                    ("Napomena", kind == .residencePermit ? s(p, 1684) : ""),
                ]),
                group("Podaci o dokumentu", [
                    ("Naziv dokumenta", kind == .residencePermit ? s(d, 1682) : ""),
                    ("Dokument izdaje", s(d, 1551)),
                    ("Broj dokumenta", s(d, 1546)),
                    ("Datum izdavanja", formatCardDate(s(d, 1549))),
                    ("Važi do", expiry),
                ]),
            ])
    }
}

// MARK: - Medical card

enum MedicalCard {
    static func make(document d: [Int: [UInt8]], fixed f: [Int: [UInt8]], variable v: [Int: [UInt8]], admin a: [Int: [UInt8]]) -> CardDocument {
        let s = TLV.string, u = TLV.utf16
        let gender = s(a, 1603) == "01" ? "Muško" : s(a, 1603) == "02" ? "Žensko" : ""
        var street = u(a, 1605)
        if !u(a, 1610).isEmpty { street += " " + u(a, 1610) }
        if !u(a, 1611).isEmpty { street += ", ulaz " + u(a, 1611) }
        if !u(a, 1612).isEmpty { street += ", stan " + u(a, 1612) }
        let validUntil = TLV.bool(v, 1587) ? "Trajno" : formatCardDate(s(v, 1586))
        let carrier = join(u(a, 1622), u(a, 1620))
        let given = u(f, 1572).isEmpty ? u(f, 1573) : u(f, 1572)
        let surname = u(f, 1570).isEmpty ? u(f, 1571) : u(f, 1570)
        let taxID = s(a, 1632).isEmpty ? s(a, 1633) : s(a, 1632)

        return CardDocument(
            kind: .medical,
            givenName: given, surname: surname, personalNumber: s(a, 1604),
            photo: nil, expiry: formatCardDate(s(d, 1558)),
            groups: [
                group("Osiguranik", [
                    ("Prezime", surname),
                    ("Ime", given),
                    ("Ime jednog roditelja", u(a, 1601)),
                    ("Datum rođenja", formatCardDate(s(f, 1574))),
                    ("Pol", gender),
                    ("JMBG", s(a, 1604)),
                    ("LBO", s(f, 1569)),
                    ("Broj zdravstvene kartice", s(d, 1555)),
                ]),
                group("Adresa", [
                    ("Ulica i broj", street),
                    ("Mesto, opština i država", join(u(a, 1608), u(a, 1607), u(a, 1626))),
                    ("Poštanski broj", s(a, 1606)),
                ]),
                group("Osiguranje", [
                    ("Overena do (upisano na kartici)", validUntil),
                    ("Osnov osiguranja", join(s(a, 1614), u(a, 1615))),
                    ("Datum početka osiguranja", formatCardDate(s(a, 1624))),
                    ("Nosilac osiguranja", carrier),
                    ("Srodstvo sa nosiocem", u(a, 1616)),
                    ("JMBG nosioca", s(a, 1618)),
                    ("LBO nosioca", s(a, 1619)),
                    ("Obveznik uplate doprinosa", u(a, 1630)),
                    ("Sedište obveznika", u(a, 1631)),
                    ("PIB / matični broj obveznika", taxID),
                    ("Šifra delatnosti", s(a, 1634)),
                ]),
                group("Podaci o dokumentu", [
                    ("Izdaje", u(d, 1553)),
                    ("Filijala", u(a, 1628)),
                    ("Ispostava", u(a, 1629)),
                    ("Datum izdavanja", formatCardDate(s(d, 1557))),
                    ("Kartica važi do", formatCardDate(s(d, 1558))),
                ]),
            ])
    }
}

// MARK: - Vehicle registration card

enum VehicleCard {
    static let noEnd = "Bez roka važenja"

    static func make(_ t: BER.Node) -> CardDocument {
        let reg = t.string(0x71, 0x81)
        let make = t.string(0x71, 0xA3, 0x87), model = t.string(0x71, 0xA3, 0x89)
        // New cards carry 9999 (issued without an end date); old dated ones stay valid by law as well.
        let rawExpiry = t.string(0x71, 0x8D)
        let expiry = rawExpiry.hasPrefix("9999") ? VehicleCard.noEnd : formatYMD(rawExpiry)
        var userSurname = t.string(0x71, 0xA1, 0xA9, 0x83), userName = t.string(0x71, 0xA1, 0xA9, 0x84)
        var userAddress = t.string(0x71, 0xA1, 0xA9, 0x85)
        if (userSurname + userName + userAddress).isEmpty {
            userSurname = t.string(0x72, 0xA1, 0xA9, 0x83); userName = t.string(0x72, 0xA1, 0xA9, 0x84)
            userAddress = t.string(0x72, 0xA1, 0xA9, 0x85)
        }
        return CardDocument(
            kind: .vehicle,
            givenName: reg, surname: [make, model].filter { !$0.isEmpty }.joined(separator: " "),
            personalNumber: t.string(0x71, 0x8A),
            photo: nil, expiry: expiry,
            groups: [
                group("Podaci o dokumentu", [
                    ("Registarska oznaka", reg),
                    ("Datum izdavanja", formatYMD(t.string(0x71, 0x8E))),
                    ("Važi do", expiry),
                    ("Saobraćajnu izdao", join(t.string(0x71, 0x9F33), t.string(0x71, 0x9F35), t.string(0x71, 0x9F36))),
                    ("Broj saobraćajne", t.string(0x71, 0x9F38)),
                    ("Serijski broj", t.string(0x72, 0xC9)),
                ]),
                group("Vlasnik", [
                    ("Prezime ili naziv", t.string(0x71, 0xA1, 0xA2, 0x83)),
                    ("Ime", t.string(0x71, 0xA1, 0xA2, 0x84)),
                    ("Adresa", t.string(0x71, 0xA1, 0xA2, 0x85)),
                    ("JMBG / matični broj vlasnika", t.string(0x72, 0xC2)),
                ]),
                group("Korisnik", [
                    ("Prezime ili naziv korisnika", userSurname),
                    ("Ime korisnika", userName),
                    ("Adresa korisnika", userAddress),
                    ("JMBG / matični broj korisnika", t.string(0x72, 0xC3)),
                ]),
                group("Vozilo", [
                    ("Marka", make),
                    ("Model", model),
                    ("Tip", t.string(0x71, 0xA3, 0x88)),
                    ("Kategorija", t.string(0x72, 0x98)),
                    ("Datum prve registracije", formatYMD(t.string(0x71, 0x82))),
                    ("Godina proizvodnje", t.string(0x72, 0xC5)),
                    ("Boja", t.string(0x72, 0x9F24)),
                    ("Broj šasije", t.string(0x71, 0x8A)),
                    ("Broj motora", t.string(0x72, 0xA5, 0x9E)),
                    ("Zapremina motora (cm³)", t.string(0x71, 0xA5, 0x90)),
                    ("Snaga motora (kW)", t.string(0x71, 0xA5, 0x91)),
                    ("Pogonsko gorivo", t.string(0x71, 0xA5, 0x92)),
                    ("Masa (kg)", t.string(0x71, 0x8C)),
                    ("Najveća dozvoljena masa (kg)", t.string(0x71, 0xA4, 0x8B)),
                    ("Nosivost (kg)", t.string(0x72, 0xC4)),
                    ("Odnos snaga/masa", t.string(0x71, 0x93)),
                    ("Broj osovina", t.string(0x72, 0x99)),
                    ("Broj mesta za sedenje", t.string(0x71, 0xA6, 0x94)),
                    ("Broj mesta za stajanje", t.string(0x71, 0xA6, 0x95)),
                    ("Homologacijska oznaka", t.string(0x71, 0x8F)),
                ]),
            ])
    }
}

// MARK: - Cyrillic labels and CSV

/// Serbian Latin <-> Cyrillic. The whole app (and the printout) follows one setting, "uiCyrillic".
enum Script {
    static let key = "uiCyrillic"
    static var isCyrillic: Bool { UserDefaults.standard.bool(forKey: key) }

    private static let digraphs = ["Lj": "Љ", "LJ": "Љ", "lj": "љ", "Nj": "Њ", "NJ": "Њ", "nj": "њ", "Dž": "Џ", "DŽ": "Џ", "dž": "џ"]
    private static let letters: [Character: String] = [
        "A": "А", "B": "Б", "V": "В", "G": "Г", "D": "Д", "Đ": "Ђ", "E": "Е", "Ž": "Ж", "Z": "З", "I": "И",
        "J": "Ј", "K": "К", "L": "Л", "M": "М", "N": "Н", "O": "О", "P": "П", "R": "Р", "S": "С", "T": "Т",
        "Ć": "Ћ", "U": "У", "F": "Ф", "H": "Х", "C": "Ц", "Č": "Ч", "Š": "Ш",
        "a": "а", "b": "б", "v": "в", "g": "г", "d": "д", "đ": "ђ", "e": "е", "ž": "ж", "z": "з", "i": "и",
        "j": "ј", "k": "к", "l": "л", "m": "м", "n": "н", "o": "о", "p": "п", "r": "р", "s": "с", "t": "т",
        "ć": "ћ", "u": "у", "f": "ф", "h": "х", "c": "ц", "č": "ч", "š": "ш",
    ]
    private static let toLatin: [Character: String] = {
        var m: [Character: String] = [:]
        for (k, v) in letters { m[Character(v)] = String(k) }
        m["Љ"] = "Lj"; m["љ"] = "lj"; m["Њ"] = "Nj"; m["њ"] = "nj"; m["Џ"] = "Dž"; m["џ"] = "dž"
        return m
    }()
    /// Names of programs, formats and services that stay in Latin script in Cyrillic text.
    private static let keepLatin: Set<String> = [
        "Safari", "Chrome", "Brave", "Edge", "Firefox", "Vivaldi", "Adobe", "Reader", "Finder", "Mac", "macOS", "GitHub",
        "eIsprava", "ConsentID", "Excel", "CSV", "PDF", "PAdES", "CMS", "eID", "ID", "CA", "OK", "Cmd", "Launchpad", "Terminal",
        "System", "Settings", "Notifications", "Always", "Allow", "Shut", "Down", "Preview", "SEF", "RFZO", "Mobi", "SMS",
        "Auth", "Sign", "OpenDocument", "RTF", "HTML", "doc", "docx", "odt", "rtf", "html", "USB", "SmartBox", "Acrobat",
        "Apple", "Google", "Microsoft", "Office", "Pages", "Numbers", "Keynote", "Outlook", "Gmail", "Touch", "Face",
        "LibreOffice", "Library", "LaunchAgents", "Enter", "Tab", "Esc", "Option", "Control", "Shift", "Return",
        "Email", "EUR", "USD", "RSD", "UUID", "URL", "QR", "NFC", "PKCS", "API", "TLS", "IBAN", "BIC", "DigiCert", "FreeTSA",
        "pdf", "csv", "zip", "dmg", "pkg", "png", "jpg", "jpeg", "heic", "cer", "crt", "pem", "p12", "pfx", "xml", "txt", "xlsx",
    ]

    /// Text in the script the user picked. Card data is converted too.
    static func ui(_ s: String) -> String { isCyrillic ? cyrillic(s) : latin(s) }

    /// Vehicle card fields that stay as written in either script: make, model, plate and codes are Latin names.
    static let keptFields: Set<String> = ["Registarska oznaka", "Marka", "Model", "Tip", "Kategorija", "Broj šasije", "Broj motora",
                                          "Homologacijska oznaka", "Serijski broj", "Broj saobraćajne"]
    static func value(_ f: Field) -> String { keptFields.contains(f.label) ? f.value : ui(f.value) }

    /// Serbian Cyrillic to Latin (Љ Њ Џ become LJ NJ DŽ inside upper-case words).
    static func latin(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { (0x0400...0x04FF).contains($0.value) }) else { return s }
        let chars = Array(s)
        var out = ""
        for (i, c) in chars.enumerated() {
            guard var l = toLatin[c] else { out.append(c); continue }
            if l.count == 2 || l == "Dž", c.isUppercase {
                let nextUpper = i + 1 < chars.count && chars[i + 1].isUppercase
                let prevUpper = i > 0 && chars[i - 1].isUppercase
                if nextUpper || (prevUpper && !(i + 1 < chars.count && chars[i + 1].isLowercase)) { l = l.uppercased() }
            }
            out += l
        }
        return out
    }

    /// Serbian Latin to Cyrillic. Web addresses, file names and the names in `keepLatin` stay as they are,
    /// and so does any word with q, w, x or y (a foreign word).
    static func cyrillic(_ s: String) -> String {
        // Text wrapped by verbatim() (reader and certificate names) stays exactly as it is.
        if s.contains("\u{2068}") {
            return s.split(separator: "\u{2068}", omittingEmptySubsequences: false).enumerated().map { i, part in
                guard i > 0, let end = part.firstIndex(of: "\u{2069}") else { return cyrillic(String(part)) }
                return "\u{2068}" + String(part[...end]) + cyrillic(String(part[part.index(after: end)...]))
            }.joined()
        }
        var out = "", word = "", chunk = ""
        func flushWord() {
            if word.isEmpty { return }
            let camel = word.dropFirst().contains(where: \.isUppercase) && word.contains(where: \.isLowercase)
                && !(word.first == "e" && word.dropFirst().first?.isUppercase == true)
            let foreign = keepLatin.contains(word) || camel || word.lowercased().contains(where: { "qwxy".contains($0) })
                || keepLatin.contains { $0.count >= 5 && word.hasPrefix($0) && word.count - $0.count <= 3 }   // Finderu, Safariju
            out += foreign ? word : convert(word)
            word = ""
        }
        func flushChunk() {
            // A chunk is a run without spaces: keep addresses, files and e-mail as they are.
            let isAddress = chunk.contains("/") || chunk.contains("@") || chunk.range(of: #"[A-Za-z]\.[A-Za-z]"#, options: .regularExpression) != nil
                || chunk.range(of: #"(^|[^A-Za-z])\.[a-z0-9]{2,5}\b"#, options: .regularExpression) != nil
                || chunk.range(of: #"[A-Za-z]"#, options: .regularExpression) != nil && chunk.range(of: #"[0-9]"#, options: .regularExpression) != nil   // BG123AB, VIN
            if isAddress { out += chunk } else {
                for c in chunk {
                    if c.isLetter, c.unicodeScalars.allSatisfy({ $0.value < 0x0400 }) { word.append(c) } else { flushWord(); out.append(c) }
                }
                flushWord()
            }
            chunk = ""
        }
        for c in s {
            if c.isWhitespace { flushChunk(); out.append(c) } else { chunk.append(c) }
        }
        flushChunk()
        return out
    }

    private static func convert(_ w: String) -> String {
        var x = w
        for (k, v) in digraphs { x = x.replacingOccurrences(of: k, with: v) }
        return String(x.flatMap { letters[$0] ?? String($0) })
    }
}

/// Shorthand for views: text in the script the user picked.
func t(_ s: String) -> String { Script.ui(s) }

/// Marks a name (reader, certificate issuer) that t() must leave in its own script and spelling.
func verbatim(_ s: String) -> String { "\u{2068}\(s)\u{2069}" }

enum CSV {
    /// Any table for Excel: ";" separator, quoted cells, UTF-8 BOM.
    static func table(_ rows: [[String]]) -> Data {
        func cell(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return Data([0xEF, 0xBB, 0xBF]) + Data(rows.map { $0.map(cell).joined(separator: ";") }.joined(separator: "\r\n").utf8)
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd.MM.yyyy. HH:mm"
        return f.string(from: d)
    }

    /// Excel in Serbian locale expects ";" and a UTF-8 BOM.
    static func make(_ docs: [CardDocument]) -> Data {
        var columns = ["Dokument", "Očitano"]
        for d in docs { for g in d.groups { for f in g.fields where !columns.contains(f.label) { columns.append(f.label) } } }
        let time = DateFormatter()
        time.dateFormat = "dd.MM.yyyy. HH:mm"
        func cell(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var lines = [columns.map(cell).joined(separator: ";")]
        for d in docs {
            var row = [d.kind.rawValue, time.string(from: d.readAt)]
            let values = Dictionary(d.groups.flatMap(\.fields).map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
            row += columns.dropFirst(2).map { values[$0] ?? "" }
            lines.append(row.map(cell).joined(separator: ";"))
        }
        return Data([0xEF, 0xBB, 0xBF]) + Data(lines.joined(separator: "\r\n").utf8)
    }
}
