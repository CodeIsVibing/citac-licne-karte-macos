import SwiftUI

// MARK: - Templates

/// A contract template: who takes part (read from cards), what is typed in, and the text.
/// Cards fill the parties in any order: an ID card goes to the first empty person,
/// a vehicle registration card to the vehicle.
struct ContractTemplate: Identifiable {
    enum Kind { case person, vehicle }
    struct Role { let key: String; let title: String; var kind: Kind = .person; var signs = true }
    enum InputKind: Equatable { case text, longText, amount, date, choice([String]) }
    /// `remember`: kept for the next document (the firm's name, the clerk), per template.
    struct Input { let key: String; let label: String; var placeholder = ""; let kind: InputKind; var optional = false; var remember = false }
    /// `field`: "label: value" row of a form; `photo`: the face photo from the card.
    enum Block { case title(String), intro(String), article(String), para(String), center(String), field(String, String), photo(Data?) }

    let id: String
    let title: String
    let symbol: String
    let summary: String
    let roles: [Role]
    let inputs: [Input]
    let copies: Int
    var note: String? = nil
    /// Forms for firms (Poslovni package), shown under "Obrasci za firme" instead of "Ugovori".
    var business = false
    /// Signers who are not read from a card (the firm's clerk, a client), each with the name from an input.
    var staff: [(title: String, input: String)] = []
    let body: @MainActor (ContractDraft) -> [Block]

    var hasAmount: Bool { inputs.contains { $0.kind == .amount } }
    /// Contracts between two parties, where a party can be a company represented by the person whose card is read.
    var allowsCompany: Bool { !["receipt", "poa", "drive", "travel", "aml", "buyback", "member", "school", "seasonal", "rentacar", "workorder"].contains(id) }
}

/// A company as a contract party; the card read for the role is its representative's.
struct Company: Equatable {
    var name = "", address = "", pib = "", mb = "", position = "direktor"

    /// PIB check digit, ISO 7064 MOD 11,10.
    static func validPIB(_ s: String) -> Bool {
        let d = s.compactMap(\.wholeNumberValue)
        guard s.count == 9, d.count == 9 else { return false }
        var p = 10
        for x in d.dropLast() { let t = (p + x) % 10; p = (2 * (t == 0 ? 10 : t)) % 11 }
        return (11 - p) % 10 == d[8]
    }
    static func validMB(_ s: String) -> Bool { s.count == 8 && s.allSatisfy(\.isNumber) }
}

extension ContractTemplate {
    static let all: [ContractTemplate] = [vehicleSale, goodsSale, flatLease, loan, powerOfAttorney,
                                          receipt, deposit, gift, vehicleAuthorization, flatHandover,
                                          workContract, officeLease, vehicleRental, vehicleHandover, childTravel]
    /// "Obrasci za firme" (Poslovni).
    static let business: [ContractTemplate] = [aml, buyback, membership, drivingSchool, seasonal, temporaryWork, consignment, rentACar, workOrder]

    @MainActor static func closing(_ d: ContractDraft, copies: Int) -> [Block] {
        [.article("Član \(d.articleCount + 1)."),
         .para("Za sve što nije uređeno ovim ugovorom primenjuju se odredbe Zakona o obligacionim odnosima. Ugovorne strane će sporove rešavati sporazumno, a ako to nije moguće, nadležan je stvarno nadležan sud u mestu zaključenja ugovora."),
         .article("Član \(d.articleCount + 2)."),
         .para("Ugovor je sačinjen u \(copies) (\(ContractText.words(copies, feminine: false))) istovetna primerka, od kojih svaka ugovorna strana zadržava po jedan\(copies > 2 ? ", a jedan je za nadležni organ" : "")."),
        ]
    }

    // MARK: Forms for firms

    static let aml = ContractTemplate(
        id: "aml", title: "Identifikacija stranke", symbol: "person.badge.shield.checkmark",
        summary: "Za menjačnice, agencije, računovođe i druge obveznike zakona o pranju novca: podaci, fotografija, datum i vreme.",
        roles: [Role(key: "client", title: "Stranka")],
        inputs: [Input(key: "firm", label: "Obveznik", placeholder: "npr. Menjačnica Primer, Beograd", kind: .text, remember: true),
                 Input(key: "staff", label: "Identifikaciju vrši", placeholder: "ime i prezime zaposlenog", kind: .text, remember: true),
                 Input(key: "purpose", label: "Svrha poslovnog odnosa ili transakcije", placeholder: "npr. kupovina deviza", kind: .text, optional: true),
                 Input(key: "pep", label: "Stranka je funkcioner", kind: .choice(["Ne", "Da"]))],
        copies: 1,
        note: "Obrazac se čuva najmanje 10 godina od okončanja poslovnog odnosa ili izvršene transakcije. Za stranku koja je funkcioner zakon traži i podatke o poreklu imovine i saglasnost rukovodioca.",
        business: true, staff: [("Identifikaciju izvršio", "staff")],
        body: { d in
            var b: [Block] = [.title("PODACI O IDENTIFIKACIJI STRANKE"),
                              .center("prema Zakonu o sprečavanju pranja novca i finansiranja terorizma"),
                              .field("Obveznik", d.text("firm")), .photo(d.parties["client"]?.photo)]
            b += d.personFields("client", ["Prezime", "Ime", "Ime jednog roditelja", "JMBG", "Datum rođenja", "Mesto rođenja",
                                           "Prebivalište", "Državljanstvo", "Lični dokument", "Broj dokumenta", "Dokument izdaje",
                                           "Datum izdavanja", "Važi do"])
            b += [.field("Način identifikacije", "uvid u lični dokument u prisustvu stranke i očitavanje čipa dokumenta"),
                  .field("Datum i vreme", d.readTime("client")),
                  .field("Identifikaciju izvršio", d.text("staff"))]
            if !d.text("purpose").isEmpty { b.append(.field("Svrha i namena", d.text("purpose"))) }
            b.append(.para(""))
            b.append(.para(d.text("pep") == "Da"
                ? "Stranka izjavljuje da je funkcioner, član uže porodice funkcionera ili bliži saradnik funkcionera."
                : "Stranka izjavljuje da nije funkcioner, član uže porodice funkcionera ni bliži saradnik funkcionera."))
            b.append(.para("Ovaj dokument je očitani izvod ličnog dokumenta stranke. Stranka potpisom potvrđuje da su podaci tačni."))
            return b
        })

    static let buyback = ContractTemplate(
        id: "buyback", title: "Otkupni list", symbol: "scalemass",
        summary: "Otkup zlata, sekundarnih sirovina i polovne robe: podaci prodavca, roba i iznos.",
        roles: [Role(key: "seller", title: "Prodavac")],
        inputs: [Input(key: "firm", label: "Otkupljivač", placeholder: "npr. Zlatara Primer, Novi Sad", kind: .text, remember: true),
                 Input(key: "number", label: "Broj otkupnog lista", placeholder: "npr. 125/2026", kind: .text, optional: true),
                 Input(key: "items", label: "Roba", placeholder: "npr. zlatni lančić, 585, 12,4 g", kind: .longText),
                 Input(key: "price", label: "Iznos", placeholder: "npr. 45000", kind: .amount),
                 Input(key: "payment", label: "Isplata", kind: .choice(["Gotovina", "Na račun"])),
                 Input(key: "account", label: "Račun prodavca", placeholder: "samo za isplatu na račun", kind: .text, optional: true),
                 Input(key: "staff", label: "Otkup vrši", placeholder: "ime i prezime zaposlenog", kind: .text, remember: true)],
        copies: 2, business: true, staff: [("Otkupljivač", "staff")],
        body: { d in
            let number = d.text("number").isEmpty ? "" : " br. \(d.text("number"))"
            var b: [Block] = [.title("OTKUPNI LIST\(number)"), .field("Otkupljivač", d.text("firm")), .field("Datum i vreme", d.readTime("seller")),
                              .article("Prodavac")]
            b += d.personFields("seller", ["Ime i prezime", "JMBG", "Prebivalište", "Lični dokument", "Broj dokumenta", "Dokument izdaje"])
            b += [.article("Otkupljena roba"), .para(d.text("items")), .field("Iznos", d.amount("price"))]
            let cash = d.text("payment") != "Na račun"
            b.append(.field("Isplata", cash ? "u gotovini" : "na račun \(d.text("account").isEmpty ? "____________________" : d.text("account"))"))
            b.append(.para(""))
            b.append(.para("Prodavac izjavljuje da je vlasnik robe, da roba nije pribavljena krivičnim delom i da na njoj ne postoje prava trećih lica. "
                + (cash ? "Prodavac potpisom potvrđuje da je iznos primio u celosti." : "Otkupljivač uplaćuje iznos na račun prodavca u roku od 3 dana.")))
            return b
        })

    static let membership = ContractTemplate(
        id: "member", title: "Pristupnica", symbol: "person.2",
        summary: "Teretane, sportski klubovi, udruženja i biblioteke: podaci člana i saglasnost za obradu podataka.",
        roles: [Role(key: "member", title: "Član")],
        inputs: [Input(key: "org", label: "Klub ili udruženje", placeholder: "npr. Sportski klub Primer", kind: .text, remember: true),
                 Input(key: "kind", label: "Vrsta članstva", placeholder: "npr. mesečna članarina", kind: .text, optional: true),
                 Input(key: "phone", label: "Telefon", placeholder: "npr. 064 123 4567", kind: .text, optional: true),
                 Input(key: "email", label: "Email", placeholder: "npr. ime@primer.rs", kind: .text, optional: true)],
        copies: 1,
        note: "Pristupnica namerno nema JMBG ni broj lične karte: za vođenje članstva nisu potrebni, a zakon dozvoljava samo podatke neophodne za svrhu obrade.",
        business: true,
        body: { d in
            var b: [Block] = [.title("PRISTUPNICA"), .center(d.text("org")), .photo(d.parties["member"]?.photo)]
            b += d.personFields("member", ["Ime i prezime", "Datum rođenja", "Prebivalište"])
            b += [.field("Telefon", d.text("phone")), .field("Email", d.text("email"))]
            if !d.text("kind").isEmpty { b.append(.field("Vrsta članstva", d.text("kind"))) }
            b.append(.field("Datum pristupanja", ContractText.date(d.date)))
            b.append(.para(""))
            b.append(.para("Pristupam u članstvo: \(d.text("org")). Obavezujem se da poštujem pravila i redovno izmirujem članarinu."))
            b.append(.article("Saglasnost za obradu podataka o ličnosti"))
            b.append(.para("Saglasan sam da \(d.text("org")), kao rukovalac, obrađuje moje podatke o ličnosti iz ove pristupnice, uključujući fotografiju, radi vođenja evidencije članova i ostvarivanja prava i obaveza iz članstva, u skladu sa Zakonom o zaštiti podataka o ličnosti. Podaci se čuvaju dok traje članstvo i ne dostavljaju se trećim licima, osim kada to zakon nalaže. Upoznat sam sa pravom na pristup, ispravku i brisanje podataka i sa pravom da saglasnost povučem u svakom trenutku."))
            return b
        })

    static let drivingSchool = ContractTemplate(
        id: "school", title: "Prijava kandidata za auto školu", symbol: "steeringwheel",
        summary: "Podaci kandidata poređani kao u prijavi za osposobljavanje, sa kategorijom.",
        roles: [Role(key: "candidate", title: "Kandidat")],
        inputs: [Input(key: "school", label: "Auto škola", placeholder: "npr. Auto škola Primer, Beograd", kind: .text, remember: true),
                 Input(key: "category", label: "Kategorija", placeholder: "npr. B", kind: .text),
                 Input(key: "phone", label: "Telefon", placeholder: "npr. 064 123 4567", kind: .text),
                 Input(key: "email", label: "Email", placeholder: "npr. ime@primer.rs", kind: .text, optional: true)],
        copies: 1,
        note: "Uz prijavu kandidat donosi lekarsko uverenje za vozače. Ugovor o osposobljavanju auto škola zaključuje sa kandidatom pre početka obuke.",
        business: true,
        body: { d in
            var b: [Block] = [.title("PRIJAVA ZA OSPOSOBLJAVANJE KANDIDATA ZA VOZAČA"), .center(d.text("school")), .photo(d.parties["candidate"]?.photo)]
            b += d.personFields("candidate", ["Prezime", "Ime jednog roditelja", "Ime", "JMBG", "Datum rođenja", "Mesto rođenja",
                                              "Prebivalište", "Broj dokumenta", "Dokument izdaje"])
            b += [.field("Telefon", d.text("phone")), .field("Email", d.text("email")), .field("Kategorija", d.text("category").uppercased()),
                  .field("Datum prijave", ContractText.date(d.date))]
            b.append(.para(""))
            b.append(.para("Prijavljujem se za osposobljavanje za upravljanje motornim vozilom \(d.text("category").uppercased()) kategorije. Saglasan sam da auto škola obrađuje moje podatke o ličnosti radi osposobljavanja i prijave za polaganje vozačkog ispita."))
            return b
        })

    static let seasonal = ContractTemplate(
        id: "seasonal", title: "Prijava sezonskog radnika", symbol: "leaf",
        summary: "Podaci radnika za prijavu sezonskog rada, sa poslom i periodom.",
        roles: [Role(key: "worker", title: "Radnik")],
        inputs: [Input(key: "employer", label: "Poslodavac", placeholder: "npr. Poljoprivredno gazdinstvo Primer", kind: .text, remember: true),
                 Input(key: "job", label: "Posao", placeholder: "npr. berba voća", kind: .text),
                 Input(key: "from", label: "Rad počinje", kind: .date),
                 Input(key: "to", label: "Rad se završava", kind: .date)],
        copies: 1,
        note: "Sezonski rad u poljoprivredi, šumarstvu i ribarstvu poslodavac prijavljuje elektronski, pre početka rada. Za ostale kratke poslove koristite „Privremeni i povremeni poslovi“.",
        business: true,
        body: { d in
            var b: [Block] = [.title("PODACI RADNIKA ZA PRIJAVU SEZONSKOG RADA"), .field("Poslodavac", d.text("employer")), .article("Radnik")]
            b += d.personFields("worker", ["Prezime", "Ime", "JMBG", "Datum rođenja", "Prebivalište", "Broj dokumenta"])
            b += [.article("Angažovanje"), .field("Posao", d.text("job")), .field("Period rada", "od \(d.date("from")) do \(d.date("to"))")]
            b.append(.para(""))
            b.append(.para("Saglasan sam da me poslodavac prijavi za sezonski rad i da u tu svrhu obradi moje podatke o ličnosti."))
            return b
        })

    static let temporaryWork = ContractTemplate(
        id: "temp", title: "Privremeni i povremeni poslovi", symbol: "briefcase",
        summary: "Ugovor poslodavca i radnika za poslove do 120 radnih dana u godini.",
        roles: [Role(key: "employer", title: "Poslodavac"), Role(key: "worker", title: "Radnik")],
        inputs: [Input(key: "job", label: "Poslovi", placeholder: "npr. pomoć u magacinu tokom inventara", kind: .longText),
                 Input(key: "place", label: "Mesto rada", placeholder: "npr. Beograd, Bulevar Primer 10", kind: .text),
                 Input(key: "from", label: "Rad počinje", kind: .date),
                 Input(key: "to", label: "Rad se završava", kind: .date),
                 Input(key: "pay", label: "Naknada (neto)", placeholder: "npr. 60000", kind: .amount),
                 Input(key: "per", label: "Naknada se računa", kind: .choice(["mesečno", "za ceo posao", "po danu", "po satu"]))],
        copies: 2,
        note: "Poslodavac prijavljuje radnika u Centralni registar obaveznog socijalnog osiguranja (CROSO) pre stupanja na rad i plaća porez i doprinose na naknadu. Ovi poslovi traju najviše 120 radnih dana u kalendarskoj godini.",
        business: true,
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O PRIVREMENIM I POVREMENIM POSLOVIMA")]
            b += d.intro(["employer": "Poslodavac", "worker": "Radnik"])
            b += d.article("Poslodavac angažuje Radnika na obavljanju privremenih i povremenih poslova, u skladu sa članom 197. Zakona o radu: \(d.text("job")).")
            b += d.article("Radnik obavlja poslove u mestu rada \(d.text("place")), od \(d.date("from")) do \(d.date("to")) godine. Poslovi ne traju duže od 120 radnih dana u kalendarskoj godini.")
            b += d.article("Radnik izjavljuje da je nezaposleno lice, zaposleno lice koje radi nepuno radno vreme ili korisnik starosne penzije.")
            let per = d.text("per") == "za ceo posao" ? "za ceo posao" : d.text("per")
            b += d.article("Za obavljene poslove Poslodavac isplaćuje Radniku naknadu od \(d.amount("pay")) \(per), u neto iznosu. Porez i doprinose na naknadu plaća Poslodavac. Naknada se isplaćuje na tekući račun Radnika, najkasnije 15 dana od završetka meseca u kom je posao obavljen.")
            b += d.article("Radnik obavlja poslove savesno i poštuje propise o bezbednosti i zdravlju na radu. Poslodavac obezbeđuje uslove i sredstva za rad.")
            b += d.article("Svaka ugovorna strana može otkazati ovaj ugovor pisanim obaveštenjem drugoj strani, uz otkazni rok od 3 dana.")
            b += d.article("Za sve što nije uređeno ovim ugovorom primenjuju se odredbe Zakona o radu.")
            b += d.article("Ugovor je sačinjen u 2 (dva) istovetna primerka, od kojih svaka ugovorna strana zadržava po jedan.")
            return b
        })

    static let consignment = ContractTemplate(
        id: "consign", title: "Komisiona prodaja vozila", symbol: "car.2",
        summary: "Vlasnik daje vozilo auto placu na prodaju: najniža cena, provizija i rok.",
        roles: [Role(key: "owner", title: "Komitent"), Role(key: "dealer", title: "Komisionar"),
                Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "minPrice", label: "Najniža prodajna cena", placeholder: "npr. 6000", kind: .amount),
                 Input(key: "commission", label: "Provizija", placeholder: "npr. 3% od postignute cene", kind: .text),
                 Input(key: "until", label: "Rok za prodaju", kind: .date)],
        copies: 2,
        note: "Auto plac je obično firma: kod Komisionara uključite „Zastupa firmu“ i upišite podatke placa.",
        business: true,
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O KOMISIONOJ PRODAJI MOTORNOG VOZILA")]
            b += d.intro(["owner": "Komitent", "dealer": "Komisionar"])
            b += d.article("Komitent daje nalog Komisionaru da u svoje ime, a za račun Komitenta, proda motorno vozilo sa sledećim podacima: \(d.vehicleText).")
            b += d.article("Komitent izjavljuje da je vlasnik vozila, da na vozilu ne postoje prava trećih lica, zaloga ni zabrana raspolaganja i da vozilo nije predmet spora.")
            b += d.article("Komisionar ne sme prodati vozilo po ceni nižoj od \(d.amount("minPrice")) bez pisane saglasnosti Komitenta.")
            b += d.article("Za izvršen nalog Komisionaru pripada provizija: \(d.text("commission")). Provizija se naplaćuje iz postignute cene.")
            b += d.article("Komitent danom potpisivanja ovog ugovora predaje Komisionaru vozilo, ključeve i saobraćajnu dozvolu. Komisionar čuva vozilo pažnjom dobrog privrednika i odgovara za štetu nastalu dok je vozilo kod njega.")
            b += d.article("Komisionar isplaćuje Komitentu postignutu cenu umanjenu za proviziju u roku od 3 dana od prodaje i predaje mu primerak kupoprodajnog ugovora.")
            b += d.article("Ako vozilo ne bude prodato do \(d.date("until")) godine, Komisionar vraća Komitentu vozilo, ključeve i dokumentaciju, bez naknade, osim ako ugovorne strane pisano produže rok.")
            return b + closing(d, copies: 2)
        })

    static let rentACar = ContractTemplate(
        id: "rentacar", title: "Rent-a-car ugovor", symbol: "car.circle",
        summary: "Najam vozila firme: korisnik sa lične karte, vozilo sa saobraćajne, vozačka, period, cena, depozit i stanje vozila.",
        roles: [Role(key: "renter", title: "Korisnik"), Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "firm", label: "Davalac (firma)", placeholder: "npr. Rent Primer doo, Beograd, PIB 100000000", kind: .text, remember: true),
                 Input(key: "license", label: "Broj vozačke dozvole korisnika", placeholder: "sa vozačke dozvole", kind: .text),
                 Input(key: "licenseUntil", label: "Vozačka važi do", placeholder: "npr. 15.06.2031.", kind: .text, optional: true),
                 Input(key: "from", label: "Preuzimanje", kind: .date),
                 Input(key: "to", label: "Vraćanje", kind: .date),
                 Input(key: "price", label: "Cena najma za ceo period", placeholder: "npr. 150", kind: .amount),
                 Input(key: "deposit", label: "Depozit", placeholder: "npr. 300", kind: .amount, optional: true),
                 Input(key: "km", label: "Kilometraža pri preuzimanju", placeholder: "npr. 84.250", kind: .text),
                 Input(key: "fuel", label: "Gorivo pri preuzimanju", kind: .choice(["Pun rezervoar", "Tri četvrtine", "Pola", "Četvrtina"])),
                 Input(key: "limit", label: "Dozvoljena kilometraža", placeholder: "npr. 300 km dnevno, ili neograničeno", kind: .text, optional: true),
                 Input(key: "abroad", label: "Vožnja u inostranstvu", kind: .choice(["Nije dozvoljena", "Dozvoljena"])),
                 Input(key: "damage", label: "Oštećenja pri preuzimanju", placeholder: "npr. ogrebotina na zadnjem braniku levo", kind: .longText, optional: true),
                 Input(key: "staff", label: "Vozilo predaje", placeholder: "ime i prezime zaposlenog", kind: .text, remember: true)],
        copies: 2,
        note: "Vozačka dozvola nema čip koji se čita: broj i rok prepišite sa dozvole i proverite da li kategorija odgovara vozilu.",
        business: true, staff: [("Za davaoca", "staff")],
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O NAJMU VOZILA"),
                              .intro("zaključen dana \(ContractText.date(d.date)) godine u mestu \(d.place.isEmpty ? "__________" : d.place), između:"),
                              .para("1. \(d.text("firm")) (u daljem tekstu: Davalac),"), .center("i"),
                              .para("2. \(d.person("renter")), vozačka dozvola broj \(d.text("license"))\(d.text("licenseUntil").isEmpty ? "" : ", važi do \(d.text("licenseUntil"))") (u daljem tekstu: Korisnik).")]
            b += d.article("Davalac daje, a Korisnik uzima u najam motorno vozilo sa sledećim podacima: \(d.vehicleText).")
            b += d.article("Najam traje od \(d.date("from")) do \(d.date("to")) godine. Korisnik preuzima vozilo sa stanjem kilometraže \(d.text("km")) km i gorivom: \(d.text("fuel").lowercased()), ispravno i sa saobraćajnom dozvolom, i vraća ga u istom stanju i sa istom količinom goriva."
                + (d.text("damage").isEmpty ? " Vozilo pri preuzimanju nema vidljivih oštećenja." : " Vidljiva oštećenja pri preuzimanju: \(d.text("damage").trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."))
            b += d.article("Cena najma za ceo period iznosi \(d.amount("price")) i plaća se pri preuzimanju vozila."
                + (d.text("deposit").isEmpty ? "" : " Korisnik pri preuzimanju predaje depozit od \(d.amount("deposit")), koji se vraća po vraćanju vozila bez oštećenja i u ugovorenom roku.")
                + (d.text("limit").isEmpty ? "" : " Dozvoljena kilometraža: \(d.text("limit")); pređena kilometraža preko toga naplaćuje se po cenovniku Davaoca."))
            b += d.article("Korisnik upravlja vozilom lično, u skladu sa propisima o bezbednosti saobraćaja, i ne sme ga dati drugom licu na upravljanje. "
                + (d.text("abroad") == "Dozvoljena" ? "Vožnja van Republike Srbije je dozvoljena; Davalac Korisniku izdaje ovlašćenje za upravljanje vozilom." : "Korisnik ne sme vozilo izvesti iz Republike Srbije bez pisane saglasnosti Davaoca.")
                + " Kazne za saobraćajne prekršaje učinjene za vreme najma snosi Korisnik.")
            b += d.article("Štetu na vozilu koju ne pokriva osiguranje, a nastala je krivicom Korisnika, snosi Korisnik. Saobraćajnu nezgodu ili krađu Korisnik prijavljuje policiji i Davaocu bez odlaganja. Za svaki započeti dan kašnjenja sa vraćanjem vozila Korisnik plaća dnevnu cenu najma.")
            return b + closing(d, copies: 2)
        })

    static let workOrder = ContractTemplate(
        id: "workorder", title: "Radni nalog", symbol: "wrench.and.screwdriver",
        summary: "Za auto servise i vulkanizere: vozilo sa saobraćajne, klijent, kilometraža, kvar, radovi, delovi i cena.",
        roles: [Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "firm", label: "Servis", placeholder: "npr. Auto servis Primer, Novi Sad, tel. 021 000 000", kind: .text, remember: true),
                 Input(key: "number", label: "Broj naloga", placeholder: "npr. 125", kind: .text),
                 Input(key: "client", label: "Klijent", placeholder: "ime i prezime ili firma", kind: .text),
                 Input(key: "phone", label: "Telefon klijenta", placeholder: "npr. 064 123 4567", kind: .text, optional: true),
                 Input(key: "km", label: "Kilometraža", placeholder: "npr. 84.250", kind: .text),
                 Input(key: "complaint", label: "Prijavljeni kvar ili zahtev", placeholder: "npr. mali servis, škripe kočnice napred", kind: .longText),
                 Input(key: "work", label: "Izvršeni radovi", placeholder: "popunjava se pri završetku; prazno ostaje za upis rukom", kind: .longText, optional: true),
                 Input(key: "parts", label: "Ugrađeni delovi", placeholder: "npr. filter ulja, ulje 5W-30 4 l, pločice napred", kind: .longText, optional: true),
                 Input(key: "labor", label: "Cena rada", placeholder: "npr. 3000", kind: .amount, optional: true),
                 Input(key: "partsPrice", label: "Cena delova", placeholder: "npr. 8500", kind: .amount, optional: true),
                 Input(key: "staff", label: "Serviser", placeholder: "ime i prezime", kind: .text, remember: true)],
        copies: 2,
        note: "Broj naloga raste sam, od poslednjeg odštampanog. Prazna polja ostaju kao linije za upis rukom.",
        business: true, staff: [("Klijent", "client"), ("Serviser", "staff")],
        body: { d in
            d.articleCount = 0
            let money = { (k: String) in Int(d.text(k).filter(\.isNumber)) }
            // "3.000 EUR": on a work order the amount in words only takes room
            let price = { (n: Int?) in n.map { ContractText.amount($0, currency: d.currency).components(separatedBy: " (").first ?? "" } ?? "" }
            let lines = "______________________________________________________________________________\n______________________________________________________________________________"
            let total = money("labor") == nil && money("partsPrice") == nil ? nil : (money("labor") ?? 0) + (money("partsPrice") ?? 0)
            let v = d.parties["vehicle"]
            return [.title("RADNI NALOG br. \(d.text("number"))"),
                    .intro("Datum prijema: \(ContractText.date(d.date)) godine\(d.place.isEmpty ? "" : ", \(d.place)")"),
                    .field("Servis", d.text("firm")), .field("Klijent", d.text("client")), .field("Telefon", d.text("phone")),
                    .article("Vozilo"),
                    .field("Registarska oznaka", v?.value("Registarska oznaka") ?? ""),
                    .field("Marka i model", [v?.value("Marka") ?? "", v?.value("Model") ?? ""].filter { !$0.isEmpty }.joined(separator: " ")),
                    .field("Godina proizvodnje", v?.value("Godina proizvodnje") ?? ""),
                    .field("Broj šasije", v?.value("Broj šasije") ?? ""),
                    .field("Kilometraža", d.text("km").isEmpty ? "" : d.text("km") + " km"),
                    .article("Prijavljeni kvar ili zahtev"), .para(d.text("complaint")),
                    .article("Izvršeni radovi"), .para(d.text("work").isEmpty ? lines : d.text("work")),
                    .article("Ugrađeni delovi"), .para(d.text("parts").isEmpty ? lines : d.text("parts")),
                    .field("Cena rada", price(money("labor"))), .field("Cena delova", price(money("partsPrice"))),
                    .field("Ukupno", price(total)),
                    .para(""),
                    .para("Klijent potpisom ovlašćuje servis da izvrši navedene radove. Za radove i delove koji nisu navedeni servis traži saglasnost klijenta pre izvođenja. Zamenjeni delovi se na zahtev vraćaju klijentu.")]
        })

    static let vehicleSale = ContractTemplate(
        id: "vehicle", title: "Kupoprodaja vozila", symbol: "car.side",
        summary: "Prodavac, kupac i vozilo iz saobraćajne. Cena sa iznosom slovima.",
        roles: [Role(key: "seller", title: "Prodavac"), Role(key: "buyer", title: "Kupac"),
                Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "price", label: "Cena", placeholder: "npr. 5000", kind: .amount)],
        copies: 3,
        note: "Za promenu vlasnika u MUP-u potpisi na ugovoru se overavaju kod javnog beležnika.",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O KUPOPRODAJI MOTORNOG VOZILA")]
            b += d.intro(["seller": "Prodavac", "buyer": "Kupac"])
            b += d.article("Prodavac prodaje, a Kupac kupuje motorno vozilo sa sledećim podacima: \(d.vehicleText).")
            b += d.article("Prodavac izjavljuje da je vlasnik vozila iz člana 1. ovog ugovora, da na vozilu ne postoje prava trećih lica, zaloga, zabrana raspolaganja niti drugi teret i da vozilo nije predmet spora.")
            b += d.article("Kupoprodajna cena iznosi \(d.amount("price")). Kupac isplaćuje cenu Prodavcu prilikom potpisivanja ovog ugovora, a Prodavac potpisom ovog ugovora potvrđuje da je cenu primio u celosti.")
            b += d.article("Kupac izjavljuje da je vozilo pregledao i da ga kupuje u viđenom stanju. Prodavac odgovara za skrivene nedostatke koji su mu bili poznati i koje nije saopštio Kupcu.")
            b += d.article("Prodavac predaje Kupcu vozilo, ključeve, saobraćajnu dozvolu i ostalu dokumentaciju vozila danom potpisivanja ovog ugovora.")
            b += d.article("Porez na prenos apsolutnih prava i troškove prenosa prava svojine na vozilu snosi Kupac.")
            b += d.article("Prodavac je saglasan da Kupac, na osnovu ovog ugovora, kod nadležnog organa izvrši promenu vlasništva i registraciju vozila na svoje ime, bez daljeg pitanja i odobrenja Prodavca. Kupac se obavezuje da promenu vlasništva izvrši u zakonskom roku.")
            return b + closing(d, copies: 3)
        })

    static let goodsSale = ContractTemplate(
        id: "goods", title: "Kupoprodaja stvari", symbol: "shippingbox",
        summary: "Za prodaju opreme, nameštaja, mašine ili bilo koje stvari.",
        roles: [Role(key: "seller", title: "Prodavac"), Role(key: "buyer", title: "Kupac")],
        inputs: [Input(key: "item", label: "Predmet prodaje", placeholder: "npr. laptop Apple MacBook Air M2, serijski broj ...", kind: .longText),
                 Input(key: "price", label: "Cena", placeholder: "npr. 800", kind: .amount)],
        copies: 2,
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O KUPOPRODAJI")]
            b += d.intro(["seller": "Prodavac", "buyer": "Kupac"])
            b += d.article("Prodavac prodaje, a Kupac kupuje: \(d.text("item")) (u daljem tekstu: predmet prodaje).")
            b += d.article("Prodavac izjavljuje da je vlasnik predmeta prodaje i da na njemu ne postoje prava trećih lica.")
            b += d.article("Kupoprodajna cena iznosi \(d.amount("price")). Kupac isplaćuje cenu Prodavcu prilikom potpisivanja ovog ugovora, a Prodavac potpisom ovog ugovora potvrđuje da je cenu primio u celosti.")
            b += d.article("Kupac izjavljuje da je predmet prodaje pregledao i da ga kupuje u viđenom stanju. Prodavac predaje predmet prodaje Kupcu danom potpisivanja ovog ugovora.")
            return b + closing(d, copies: 2)
        })

    static let flatLease = ContractTemplate(
        id: "lease", title: "Zakup stana", symbol: "house",
        summary: "Zakupodavac i zakupac. Adresa, period, mesečna zakupnina i depozit.",
        roles: [Role(key: "landlord", title: "Zakupodavac"), Role(key: "tenant", title: "Zakupac")],
        inputs: [Input(key: "address", label: "Adresa stana", placeholder: "npr. Beograd, Krunska 12, stan 7", kind: .text),
                 Input(key: "flat", label: "Opis stana", placeholder: "npr. dvosoban stan, 54 m²", kind: .text, optional: true),
                 Input(key: "rent", label: "Mesečna zakupnina", placeholder: "npr. 600", kind: .amount),
                 Input(key: "deposit", label: "Depozit", placeholder: "npr. 600", kind: .amount, optional: true),
                 Input(key: "from", label: "Zakup počinje", kind: .date),
                 Input(key: "to", label: "Zakup ističe", kind: .date)],
        copies: 2,
        note: "Zakupodavac prijavljuje prihod od zakupa Poreskoj upravi (obrazac PP OPO na portalu ePorezi) i plaća porez na prihod od izdavanja.",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O ZAKUPU STANA")]
            b += d.intro(["landlord": "Zakupodavac", "tenant": "Zakupac"])
            let desc = d.text("flat").isEmpty ? "" : ", \(d.text("flat"))"
            b += d.article("Zakupodavac daje, a Zakupac uzima u zakup stan na adresi \(d.text("address"))\(desc) (u daljem tekstu: stan), radi stanovanja.")
            b += d.article("Zakup se zaključuje na određeno vreme, od \(d.date("from")) do \(d.date("to")) godine.")
            b += d.article("Mesečna zakupnina iznosi \(d.amount("rent")). Zakupac plaća zakupninu unapred, najkasnije do 5. u mesecu za tekući mesec.")
            if !d.text("deposit").isEmpty {
                b += d.article("Zakupac prilikom potpisivanja ovog ugovora predaje Zakupodavcu depozit u iznosu od \(d.amount("deposit")). Depozit se vraća po isteku zakupa, umanjen za eventualnu štetu na stanu i neplaćene troškove.")
            }
            b += d.article("Troškove električne energije, vode, grejanja i komunalnih usluga za vreme trajanja zakupa snosi Zakupac. Porez na imovinu snosi Zakupodavac.")
            b += d.article("Zakupac je dužan da stan koristi pažnjom dobrog domaćina, da ga ne izdaje u podzakup bez pisane saglasnosti Zakupodavca i da ga po isteku zakupa vrati u stanju u kom ga je primio, uzimajući u obzir redovnu upotrebu.")
            b += d.article("Svaka ugovorna strana može otkazati ovaj ugovor uz otkazni rok od 30 dana, pisanim obaveštenjem drugoj strani.")
            return b + closing(d, copies: 2)
        })

    static let loan = ContractTemplate(
        id: "loan", title: "Zajam novca", symbol: "banknote",
        summary: "Zajmodavac i zajmoprimac. Iznos, rok vraćanja, bez kamate.",
        roles: [Role(key: "lender", title: "Zajmodavac"), Role(key: "borrower", title: "Zajmoprimac")],
        inputs: [Input(key: "amount", label: "Iznos zajma", placeholder: "npr. 2000", kind: .amount),
                 Input(key: "due", label: "Rok vraćanja", kind: .date)],
        copies: 2,
        note: "Zajam od 10.000 evra i više mora se zaključiti kod javnog beležnika (solemnizacija) i isplatiti preko računa, ne u gotovini.",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O ZAJMU")]
            b += d.intro(["lender": "Zajmodavac", "borrower": "Zajmoprimac"])
            b += d.article(d.loanNeedsNotary
                ? "Zajmodavac daje Zajmoprimcu na zajam novčani iznos od \(d.amount("amount")). Zajmodavac uplaćuje ovaj iznos na tekući račun Zajmoprimca broj ____________________ u roku od 3 dana od zaključenja ovog ugovora."
                : "Zajmodavac daje Zajmoprimcu na zajam novčani iznos od \(d.amount("amount")). Zajmoprimac potpisom ovog ugovora potvrđuje da je ovaj iznos primio u celosti.")
            b += d.article("Zajmoprimac se obavezuje da pozajmljeni iznos vrati Zajmodavcu najkasnije do \(d.date("due")) godine. Zajam je beskamatni.")
            b += d.article("Ako Zajmoprimac ne vrati iznos u roku, dužan je da Zajmodavcu plati i zakonsku zateznu kamatu od dana dospeća do dana isplate.")
            return b + closing(d, copies: 2)
        })

    static let receipt = ContractTemplate(
        id: "receipt", title: "Priznanica", symbol: "banknote.fill",
        summary: "Potvrda da je novac primljen: ko je dao, ko je primio, iznos i osnov.",
        roles: [Role(key: "payee", title: "Primalac"), Role(key: "payer", title: "Davalac", signs: false)],
        inputs: [Input(key: "amount", label: "Iznos", placeholder: "npr. 500", kind: .amount),
                 Input(key: "basis", label: "Osnov", placeholder: "npr. kapara za vozilo, zakupnina za decembar", kind: .text)],
        copies: 2,
        body: { d in
            [.title("PRIZNANICA"),
             .para("Ja, \(d.person("payee")), potvrđujem da sam dana \(ContractText.date(d.date)) godine u mestu \(d.place.isEmpty ? "__________" : d.place) primio, odnosno primila od \(d.person("payer")) novčani iznos od \(d.amount("amount")), po osnovu: \(d.text("basis").trimmingCharacters(in: CharacterSet(charactersIn: ". "))).")]
        })

    static let deposit = ContractTemplate(
        id: "deposit", title: "Kapara", symbol: "hand.raised",
        summary: "Dogovor pre kupoprodaje: kapara, cena i rok za glavni ugovor.",
        roles: [Role(key: "seller", title: "Prodavac"), Role(key: "buyer", title: "Kupac")],
        inputs: [Input(key: "item", label: "Predmet kupoprodaje", placeholder: "npr. putnički automobil Škoda Octavia, reg. oznaka BG 123-AB", kind: .longText),
                 Input(key: "price", label: "Kupoprodajna cena", placeholder: "npr. 8000", kind: .amount),
                 Input(key: "deposit", label: "Kapara", placeholder: "npr. 500", kind: .amount),
                 Input(key: "deadline", label: "Rok za glavni ugovor", kind: .date)],
        copies: 2,
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O KAPARI")]
            b += d.intro(["seller": "Prodavac", "buyer": "Kupac"])
            b += d.article("Ugovorne strane su saglasne da najkasnije do \(d.date("deadline")) godine zaključe ugovor o kupoprodaji: \(d.text("item").trimmingCharacters(in: CharacterSet(charactersIn: ". "))), po ceni od \(d.amount("price")).")
            b += d.article("Kupac predaje Prodavcu kaparu u iznosu od \(d.amount("deposit")). Prodavac potpisom ovog ugovora potvrđuje da je kaparu primio. Kapara se uračunava u kupoprodajnu cenu.")
            b += d.article("Ako Kupac odustane od zaključenja ugovora o kupoprodaji, kapara pripada Prodavcu. Ako Prodavac odustane, dužan je da Kupcu vrati dvostruki iznos kapare.")
            return b + closing(d, copies: 2)
        })

    static let gift = ContractTemplate(
        id: "gift", title: "Poklon", symbol: "gift",
        summary: "Poklon novca ili stvari između dve osobe.",
        roles: [Role(key: "donor", title: "Poklonodavac"), Role(key: "donee", title: "Poklonoprimac")],
        inputs: [Input(key: "item", label: "Predmet poklona", placeholder: "npr. novčani iznos, nameštaj, putnički automobil ...", kind: .longText),
                 Input(key: "value", label: "Vrednost", placeholder: "npr. 1000", kind: .amount, optional: true)],
        copies: 2,
        note: "Poklon nepokretnosti mora se zaključiti kod javnog beležnika. Poklonoprimac podnosi poresku prijavu za porez na poklon u roku od 10 dana, osim kada je oslobođen (na primer supružnik, deca i roditelji).",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O POKLONU")]
            b += d.intro(["donor": "Poklonodavac", "donee": "Poklonoprimac"])
            let value = d.text("value").isEmpty ? "" : " Ugovorne strane procenjuju vrednost poklona na \(d.amount("value"))."
            b += d.article("Poklonodavac poklanja, a Poklonoprimac prima na poklon: \(d.text("item").trimmingCharacters(in: CharacterSet(charactersIn: ". "))).\(value)")
            b += d.article("Poklonodavac predaje predmet poklona Poklonoprimcu danom potpisivanja ovog ugovora. Poklonoprimac izjavljuje da poklon prihvata.")
            b += d.article("Porez na poklon, ako postoji obaveza njegovog plaćanja, snosi Poklonoprimac.")
            return b + closing(d, copies: 2)
        })

    static let vehicleAuthorization = ContractTemplate(
        id: "drive", title: "Ovlašćenje za vozilo", symbol: "car.circle",
        summary: "Vlasnik ovlašćuje drugu osobu da upravlja vozilom, i u inostranstvu.",
        roles: [Role(key: "owner", title: "Vlasnik"), Role(key: "driver", title: "Korisnik", signs: false),
                Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "until", label: "Važi do", kind: .date)],
        copies: 1,
        note: "Za prelazak granice potpis vlasnika se overava kod javnog beležnika.",
        body: { d in
            [.title("OVLAŠĆENJE ZA UPRAVLJANJE VOZILOM"),
             .para("Ja, \(d.person("owner")) (u daljem tekstu: vlasnik vozila),"),
             .center("ovlašćujem"),
             .para("\(d.person("driver")) (u daljem tekstu: korisnik),"),
             .para("da upravlja motornim vozilom sa sledećim podacima: \(d.vehicleText), u Republici Srbiji i u inostranstvu, od \(ContractText.date(d.date)) do \(d.date("until")) godine."),
             .para("Korisnik je ovlašćen da vozilo koristi u skladu sa propisima, da sa vozilom prelazi državnu granicu i da pred nadležnim organima zastupa vlasnika u vezi sa korišćenjem vozila. Korisnik nije ovlašćen da vozilo proda, optereti ili ustupi trećem licu."),
            ]
        })

    static let flatHandover = ContractTemplate(
        id: "handover", title: "Primopredaja stana", symbol: "key",
        summary: "Zapisnik uz zakup: ključevi, stanje brojila i stanje stana.",
        roles: [Role(key: "landlord", title: "Zakupodavac"), Role(key: "tenant", title: "Zakupac")],
        inputs: [Input(key: "address", label: "Adresa stana", placeholder: "npr. Beograd, Krunska 12, stan 7", kind: .text),
                 Input(key: "keys", label: "Broj ključeva", placeholder: "npr. 3", kind: .text),
                 Input(key: "power", label: "Brojilo struje", placeholder: "npr. VT 12345, NT 6789", kind: .text),
                 Input(key: "water", label: "Brojilo vode", placeholder: "npr. 345 m³", kind: .text, optional: true),
                 Input(key: "heat", label: "Gas ili grejanje", placeholder: "npr. 1234 m³ ili daljinsko", kind: .text, optional: true),
                 Input(key: "state", label: "Stanje stana i opreme", placeholder: "npr. veš mašina ispravna, ogrebotina na vratima spavaće sobe", kind: .longText, optional: true)],
        copies: 2,
        body: { d in
            let meters = [("električna energija", d.text("power")), ("voda", d.text("water")), ("gas ili grejanje", d.text("heat"))]
                .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }.joined(separator: "; ")
            var b: [Block] = [.title("ZAPISNIK O PRIMOPREDAJI STANA")]
            b += d.intro(["landlord": "Zakupodavac", "tenant": "Zakupac"], verb: "sačinjen")
            b += [.para("Zakupodavac predaje, a Zakupac preuzima stan na adresi \(d.text("address")) (u daljem tekstu: stan)."),
                  .para("Zakupac je preuzeo ključeve stana, ukupno: \(d.text("keys"))."),
                  .para("Stanje brojila na dan primopredaje: \(meters.isEmpty ? "____________________" : meters)."),
                  .para(d.text("state").isEmpty ? "Stan i oprema su predati u ispravnom stanju, bez vidljivih oštećenja."
                        : "Stanje stana i opreme: \(d.text("state").trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."),
                  .para("Zapisnik je sačinjen u 2 (dva) istovetna primerka, od kojih svaka strana zadržava po jedan.")]
            return b
        })

    static let workContract = ContractTemplate(
        id: "work", title: "Ugovor o delu", symbol: "hammer",
        summary: "Jedan posao za ugovorenu naknadu: popravka, izrada, prevod, dizajn.",
        roles: [Role(key: "client", title: "Naručilac"), Role(key: "contractor", title: "Izvršilac")],
        inputs: [Input(key: "work", label: "Posao", placeholder: "npr. izrada veb sajta prema dogovorenoj specifikaciji", kind: .longText),
                 Input(key: "fee", label: "Naknada (bruto)", placeholder: "npr. 60000", kind: .amount),
                 Input(key: "due", label: "Rok za završetak", kind: .date)],
        copies: 2,
        note: "Kada je naručilac firma ili preduzetnik, on obračunava i plaća porez i doprinose na naknadu (obrazac PPP-PD). Između dve fizičke osobe porez prijavljuje izvršilac (PP OPO).",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O DELU")]
            b += d.intro(["client": "Naručilac", "contractor": "Izvršilac"])
            b += d.article("Izvršilac se obavezuje da za Naručioca obavi sledeći posao: \(d.text("work").trimmingCharacters(in: CharacterSet(charactersIn: ". "))) (u daljem tekstu: delo).")
            b += d.article("Izvršilac se obavezuje da delo završi i preda Naručiocu najkasnije do \(d.date("due")) godine, stručno i u skladu sa pravilima struke.")
            b += d.article("Naručilac se obavezuje da Izvršiocu za izvršeno delo isplati naknadu u bruto iznosu od \(d.amount("fee")), u roku od 8 dana od predaje dela, na tekući račun Izvršioca. Porez i doprinose na naknadu obračunava i plaća isplatilac, u skladu sa zakonom.")
            b += d.article("Naručilac je dužan da pregleda delo u roku od 8 dana od predaje i da Izvršiocu bez odlaganja saopšti primedbe. Izvršilac je dužan da utvrđene nedostatke otkloni o svom trošku.")
            b += d.article("Izvršilac delo obavlja samostalno, svojim sredstvima i u vreme koje sam odredi. Ovim ugovorom ne zasniva se radni odnos.")
            return b + closing(d, copies: 2)
        })

    static let officeLease = ContractTemplate(
        id: "office", title: "Zakup poslovnog prostora", symbol: "building.2",
        summary: "Lokal ili kancelarija: zakupodavac, zakupac (i firma), zakupnina i namena.",
        roles: [Role(key: "landlord", title: "Zakupodavac"), Role(key: "tenant", title: "Zakupac")],
        inputs: [Input(key: "address", label: "Adresa prostora", placeholder: "npr. Novi Sad, Bulevar oslobođenja 10, lokal 3", kind: .text),
                 Input(key: "space", label: "Opis prostora", placeholder: "npr. poslovni prostor površine 42 m² u prizemlju", kind: .text, optional: true),
                 Input(key: "purpose", label: "Namena", placeholder: "npr. kancelarija, prodavnica", kind: .text),
                 Input(key: "rent", label: "Mesečna zakupnina", placeholder: "npr. 500", kind: .amount),
                 Input(key: "deposit", label: "Depozit", placeholder: "npr. 1000", kind: .amount, optional: true),
                 Input(key: "from", label: "Zakup počinje", kind: .date),
                 Input(key: "to", label: "Zakup ističe", kind: .date)],
        copies: 2,
        note: "Kada je zakupodavac fizička osoba, a zakupac firma, firma obračunava i plaća porez na prihod od zakupa (PPP-PD). U suprotnom zakupodavac prijavljuje prihod sam (PP OPO).",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O ZAKUPU POSLOVNOG PROSTORA")]
            b += d.intro(["landlord": "Zakupodavac", "tenant": "Zakupac"])
            let desc = d.text("space").isEmpty ? "" : ", \(d.text("space"))"
            b += d.article("Zakupodavac daje, a Zakupac uzima u zakup poslovni prostor na adresi \(d.text("address"))\(desc) (u daljem tekstu: prostor), radi korišćenja kao: \(d.text("purpose")).")
            b += d.article("Zakup se zaključuje na određeno vreme, od \(d.date("from")) do \(d.date("to")) godine.")
            b += d.article("Mesečna zakupnina iznosi \(d.amount("rent")) i plaća se unapred, najkasnije do 10. u mesecu za tekući mesec, na račun Zakupodavca. Iznos u stranoj valuti plaća se u dinarskoj protivvrednosti po srednjem kursu Narodne banke Srbije na dan plaćanja.")
            if !d.text("deposit").isEmpty {
                b += d.article("Zakupac prilikom potpisivanja ovog ugovora predaje Zakupodavcu depozit u iznosu od \(d.amount("deposit")). Depozit se vraća po isteku zakupa, umanjen za eventualnu štetu na prostoru i neplaćene troškove.")
            }
            b += d.article("Troškove električne energije, vode, grejanja, komunalnih usluga i održavanja za vreme trajanja zakupa snosi Zakupac. Zakupac ne može menjati namenu prostora, vršiti građevinske radove niti dati prostor u podzakup bez pisane saglasnosti Zakupodavca.")
            b += d.article("Svaka ugovorna strana može otkazati ovaj ugovor uz otkazni rok od 60 dana, pisanim obaveštenjem drugoj strani. Po prestanku zakupa Zakupac vraća prostor u stanju u kom ga je primio, uzimajući u obzir redovnu upotrebu.")
            return b + closing(d, copies: 2)
        })

    static let vehicleRental = ContractTemplate(
        id: "rental", title: "Najam vozila", symbol: "car.2",
        summary: "Rent-a-car ili privatno: vozilo iz saobraćajne, period, cena i depozit.",
        roles: [Role(key: "owner", title: "Davalac"), Role(key: "renter", title: "Korisnik"),
                Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "price", label: "Cena najma", placeholder: "npr. 150", kind: .amount),
                 Input(key: "deposit", label: "Depozit", placeholder: "npr. 300", kind: .amount, optional: true),
                 Input(key: "km", label: "Stanje kilometraže", placeholder: "npr. 84.250 km", kind: .text, optional: true),
                 Input(key: "from", label: "Preuzimanje", kind: .date),
                 Input(key: "to", label: "Vraćanje", kind: .date)],
        copies: 2,
        note: "Proverite vozačku dozvolu korisnika pre predaje vozila. Za vožnju u inostranstvu korisniku treba i ovlašćenje za upravljanje vozilom.",
        body: { d in
            d.articleCount = 0
            var b: [Block] = [.title("UGOVOR O NAJMU VOZILA")]
            b += d.intro(["owner": "Davalac", "renter": "Korisnik"])
            b += d.article("Davalac daje, a Korisnik uzima u najam motorno vozilo sa sledećim podacima: \(d.vehicleText).")
            let km = d.text("km").isEmpty ? "" : " Stanje kilometraže pri preuzimanju: \(d.text("km"))."
            b += d.article("Najam traje od \(d.date("from")) do \(d.date("to")) godine. Korisnik preuzima vozilo ispravno, sa punim rezervoarom i saobraćajnom dozvolom, i vraća ga u istom stanju.\(km)")
            b += d.article("Cena najma za ceo period iznosi \(d.amount("price")) i plaća se pri preuzimanju vozila." + (d.text("deposit").isEmpty ? "" : " Korisnik pri preuzimanju predaje depozit od \(d.amount("deposit")), koji se vraća po vraćanju neoštećenog vozila."))
            b += d.article("Korisnik upravlja vozilom lično, u skladu sa propisima o bezbednosti saobraćaja. Kazne za saobraćajne prekršaje učinjene za vreme najma snosi Korisnik. Korisnik ne sme vozilo dati drugom licu na upravljanje niti ga izvesti iz Republike Srbije bez pisane saglasnosti Davaoca.")
            b += d.article("Štetu na vozilu koju ne pokriva osiguranje, a nastala je krivicom Korisnika, snosi Korisnik. Saobraćajnu nezgodu Korisnik prijavljuje policiji i Davaocu bez odlaganja.")
            return b + closing(d, copies: 2)
        })

    static let vehicleHandover = ContractTemplate(
        id: "carhandover", title: "Primopredaja vozila", symbol: "arrow.left.arrow.right",
        summary: "Zapisnik uz najam, prodaju ili servis: kilometraža, gorivo, ključevi, oprema i oštećenja.",
        roles: [Role(key: "giver", title: "Predaje"), Role(key: "taker", title: "Preuzima"),
                Role(key: "vehicle", title: "Vozilo", kind: .vehicle, signs: false)],
        inputs: [Input(key: "time", label: "Vreme primopredaje", placeholder: "npr. 14:30", kind: .text, optional: true),
                 Input(key: "km", label: "Kilometraža", placeholder: "npr. 84.250", kind: .text),
                 Input(key: "fuel", label: "Gorivo", kind: .choice(["Pun rezervoar", "Tri četvrtine", "Pola", "Četvrtina", "Rezerva"])),
                 Input(key: "keys", label: "Broj ključeva", placeholder: "npr. 2", kind: .text),
                 Input(key: "equipment", label: "Oprema u vozilu", placeholder: "npr. rezervni točak, dizalica, prva pomoć, trougao, prsluk", kind: .longText, optional: true),
                 Input(key: "damage", label: "Oštećenja", placeholder: "npr. ogrebotina na zadnjem braniku levo", kind: .longText, optional: true)],
        copies: 2,
        body: { d in
            let time = d.text("time").isEmpty ? "" : " u \(d.text("time")) časova"
            var b: [Block] = [.title("ZAPISNIK O PRIMOPREDAJI VOZILA")]
            b += d.intro(["giver": "Predavalac", "taker": "Primalac"], verb: "sačinjen")
            b += [.para("Predavalac predaje, a Primalac preuzima\(time) motorno vozilo sa sledećim podacima: \(d.vehicleText)."),
                  .field("Stanje kilometraže", d.text("km").isEmpty ? "" : d.text("km") + " km"),
                  .field("Gorivo", d.text("fuel").lowercased()),
                  .field("Broj ključeva", d.text("keys")),
                  .field("Saobraćajna dozvola", "predata uz vozilo"),
                  .field("Oprema", d.text("equipment").isEmpty ? "prema stanju u vozilu" : d.text("equipment")),
                  .para(d.text("damage").isEmpty ? "Vozilo je predato bez vidljivih oštećenja."
                        : "Vidljiva oštećenja pri primopredaji: \(d.text("damage").trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."),
                  .para("Primalac je vozilo pregledao i potpisom potvrđuje da su podaci u ovom zapisniku tačni."),
                  .para("Zapisnik je sačinjen u 2 (dva) istovetna primerka, od kojih svaka strana zadržava po jedan.")]
            return b
        })

    static let childTravel = ContractTemplate(
        id: "travel", title: "Saglasnost za putovanje deteta", symbol: "airplane",
        summary: "Roditelj daje saglasnost da dete putuje u inostranstvo sa drugom osobom.",
        roles: [Role(key: "parent", title: "Roditelj"), Role(key: "companion", title: "Pratilac", signs: false)],
        inputs: [Input(key: "child", label: "Ime i prezime deteta", placeholder: "npr. Ana Petrović", kind: .text),
                 Input(key: "childID", label: "JMBG deteta", placeholder: "13 cifara", kind: .text),
                 Input(key: "passport", label: "Broj pasoša deteta", placeholder: "npr. 012345678", kind: .text, optional: true),
                 Input(key: "country", label: "Zemlja putovanja", placeholder: "npr. Grčka", kind: .text),
                 Input(key: "from", label: "Od", kind: .date),
                 Input(key: "to", label: "Do", kind: .date)],
        copies: 1,
        note: "Granična policija traži da potpis roditelja bude overen kod javnog beležnika. Ponesite overenu saglasnost i izvod iz matične knjige rođenih deteta.",
        body: { d in
            let passport = d.text("passport").isEmpty ? "" : ", broj pasoša \(d.text("passport"))"
            return [.title("SAGLASNOST ZA PUTOVANJE MALOLETNOG DETETA U INOSTRANSTVO"),
                    .para("Ja, \(d.person("parent")), kao roditelj maloletnog deteta \(d.text("child")), JMBG \(d.text("childID"))\(passport),"),
                    .center("dajem saglasnost"),
                    .para("da moje dete putuje u \(d.text("country")) i boravi tamo u periodu od \(d.date("from")) do \(d.date("to")) godine, u pratnji: \(d.person("companion"))."),
                    .para("Za vreme putovanja pratilac se stara o detetu i ovlašćen je da u ime roditelja preduzima radnje potrebne za bezbednost i zdravlje deteta, uključujući lekarsku pomoć."),
                    .para("Saglasnost se daje radi prelaska državne granice i važi do \(d.date("to")) godine.")]
        })

    static let powerOfAttorney = ContractTemplate(
        id: "poa", title: "Punomoćje", symbol: "person.badge.key",
        summary: "Vlastodavac ovlašćuje punomoćnika da ga zastupa u određenom poslu.",
        roles: [Role(key: "principal", title: "Vlastodavac"), Role(key: "agent", title: "Punomoćnik", signs: false)],
        inputs: [Input(key: "scope", label: "Šta punomoćnik sme da uradi", placeholder: "npr. da me zastupa pred MUP-om u postupku registracije vozila i preuzme registracione nalepnice", kind: .longText),
                 Input(key: "until", label: "Važi do", kind: .date)],
        copies: 1,
        note: "Za većinu postupaka pred organima i bankama punomoćje se overava kod javnog beležnika.",
        body: { d in
            [.title("PUNOMOĆJE"),
             .para("Ja, \(d.person("principal")) (u daljem tekstu: vlastodavac),"),
             .center("ovlašćujem"),
             .para("\(d.person("agent")) (u daljem tekstu: punomoćnik),"),
             .para("da u moje ime i za moj račun \(d.text("scope").trimmingCharacters(in: CharacterSet(charactersIn: ". ")))."),
             .para("Punomoćnik je ovlašćen da u tu svrhu podnosi zahteve, preuzima i potpisuje akta i preduzima sve radnje potrebne za izvršenje ovog ovlašćenja."),
             .para("Punomoćje važi do \(d.date("until")) godine ili do opoziva."),
            ]
        })
}

// MARK: - Draft (survives switching screens)

@MainActor
final class ContractDraft: ObservableObject {
    static let shared = ContractDraft()
    @Published var templateID: String?
    @Published var parties: [String: CardDocument] = [:]
    @Published var values: [String: String] = [:]
    @Published var dates: [String: Date] = [:]
    /// Parties that are companies, by role key.
    @Published var companies: [String: Company] = [:]
    /// Remembered between contracts: the office's town and the usual currency.
    @Published var currency = UserDefaults.standard.string(forKey: "contractCurrency") ?? "EUR" {
        didSet { UserDefaults.standard.set(currency, forKey: "contractCurrency") }
    }
    @Published var place = ""
    static var savedPlace: String { UserDefaults.standard.string(forKey: "contractPlace") ?? "" }
    @Published var date = Date()
    @Published var notice: String?
    var articleCount = 0

    var template: ContractTemplate? { (ContractTemplate.all + ContractTemplate.business).first { $0.id == templateID } }

    /// Templates by last use on this Mac, most recent first; never used ones keep their order.
    static func ordered(business: Bool) -> [ContractTemplate] {
        let used = UserDefaults.standard.dictionary(forKey: "contractLastUsed") as? [String: Double] ?? [:]
        return (business ? ContractTemplate.business : ContractTemplate.all).enumerated()
            .sorted { (used[$0.element.id] ?? 0, -$0.offset) > (used[$1.element.id] ?? 0, -$1.offset) }
            .map(\.element)
    }

    func start(_ t: ContractTemplate) {
        var used = UserDefaults.standard.dictionary(forKey: "contractLastUsed") as? [String: Double] ?? [:]
        used[t.id] = Date().timeIntervalSince1970
        UserDefaults.standard.set(used, forKey: "contractLastUsed")
        templateID = t.id; parties = [:]; values = [:]; companies = [:]; notice = nil; place = Self.savedPlace; date = Date()
        for i in t.inputs {
            if i.remember, let v = UserDefaults.standard.string(forKey: Self.rememberKey(t, i)) { values[i.key] = v }
            if case .choice(let options) = i.kind { values[i.key] = options.first }
        }
        if t.id == "workorder" { values["number"] = "\(UserDefaults.standard.integer(forKey: Self.workOrderKey) + 1)" }
        // End dates start ahead of today (a year for leases, less for short arrangements), never equal to the start
        let cal = Calendar.current
        let ahead: [String: DateComponents] = ["rental": DateComponents(day: 3), "rentacar": DateComponents(day: 3), "travel": DateComponents(day: 14), "work": DateComponents(month: 1),
                                               "seasonal": DateComponents(month: 1), "temp": DateComponents(month: 1), "consign": DateComponents(month: 3)]
        dates = Dictionary(uniqueKeysWithValues: t.inputs.filter { $0.kind == .date }.map { i in
            (i.key, ["to", "until", "due"].contains(i.key)
                ? cal.date(byAdding: ahead[t.id] ?? (i.key == "due" ? DateComponents(month: 3) : DateComponents(year: 1)), to: Date())!
                : Date())
        })
    }

    /// The number of the last printed or saved work order; the next one starts above it.
    static let workOrderKey = "workOrderLastNumber"

    static func rememberKey(_ t: ContractTemplate, _ i: ContractTemplate.Input) -> String { "form.\(t.id).\(i.key)" }

    func missingRole(_ t: ContractTemplate) -> ContractTemplate.Role? { t.roles.first { parties[$0.key] == nil } }

    /// Puts a freshly read card into the right place, or explains in `notice` why it does not fit.
    func take(_ doc: CardDocument) {
        guard let t = template else { return }
        notice = nil
        switch doc.kind {
        case .medical:
            notice = "Zdravstvena knjižica nema podatke potrebne za ugovor. Ubacite ličnu kartu."
        case .vehicle:
            guard let r = t.roles.first(where: { $0.kind == .vehicle }) else {
                notice = "Ovaj ugovor ne traži saobraćajnu dozvolu."; return
            }
            parties[r.key] = doc
            if t.id == "workorder" {
                if text("client").isEmpty { values["client"] = doc.field("Vlasnik") }
                if text("phone").isEmpty, let p = VehicleStore.shared.find(doc)?.phone { values["phone"] = p }
            }
        default:
            if let same = t.roles.first(where: { parties[$0.key]?.personalNumber == doc.personalNumber && $0.kind == .person }) {
                notice = "Ova lična karta je već upisana (\(same.title)). Izvadite je i ubacite karticu sledeće osobe."
                return
            }
            guard let r = t.roles.first(where: { $0.kind == .person && parties[$0.key] == nil }) else {
                notice = "Sve strane su već upisane. Da zamenite nekog, kliknite „Promeni“ pored imena."; return
            }
            parties[r.key] = doc
            if place.isEmpty {
                place = doc.value("Prebivalište", "Prebivalište i adresa stana").components(separatedBy: ", ").first?.capitalized ?? ""
            }
        }
    }

    // Text helpers for the templates
    func text(_ key: String) -> String { values[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines) }
    func date(_ key: String) -> String { ContractText.date(dates[key] ?? Date()) }
    func amount(_ key: String) -> String { ContractText.amount(Int(text(key).filter(\.isNumber)) ?? 0, currency: currency) }

    func person(_ key: String) -> String {
        guard let d = parties[key] else { return "____________________" }
        if let c = companies[key] {
            let blank = "__________"
            return "\(c.name.isEmpty ? blank : c.name), sa sedištem \(c.address.isEmpty ? blank : c.address), PIB \(c.pib.isEmpty ? blank : c.pib), matični broj \(c.mb.isEmpty ? blank : c.mb), koje zastupa \(c.position.isEmpty ? "zastupnik" : c.position) \(individual(d))"
        }
        return individual(d)
    }

    private func individual(_ d: CardDocument) -> String {
        var s = d.fullName
        s += d.kind == .id ? ", JMBG \(d.personalNumber)" : ", evidencijski broj \(d.personalNumber)"
        let addr = d.value("Prebivalište", "Prebivalište i adresa stana")
        if !addr.isEmpty { s += ", sa prebivalištem: \(addr)" }
        let no = d.value("Broj dokumenta"), by = d.value("Dokument izdaje")
        if !no.isEmpty { s += d.kind == .id ? ", broj lične karte \(no)" : ", broj dokumenta \(no)" }
        if !by.isEmpty { s += ", izdate od \(by)" }
        return s
    }

    /// Form rows with the data of the card read for `key`, in the order asked.
    func personFields(_ key: String, _ labels: [String]) -> [ContractTemplate.Block] {
        guard let d = parties[key] else { return labels.map { .field($0, "") } }
        return labels.compactMap { label -> ContractTemplate.Block? in
            let v = d.field(label)
            // Foreigners: the same row under its own name; empty optional rows are left out
            if label == "JMBG" && d.kind != .id { return .field("Evidencijski broj stranca", v) }
            if label == "Ime jednog roditelja" && v.isEmpty { return nil }
            return .field(label, v)
        }
    }

    /// "04.12.2026. u 14:05 časova": when the card was read, the moment of identification.
    func readTime(_ key: String) -> String {
        let at = parties[key]?.readAt ?? Date()
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return "\(ContractText.date(at)) u \(f.string(from: at)) časova"
    }

    var vehicleText: String {
        guard let v = parties["vehicle"] else { return "____________________" }
        let pairs: [(String, String)] = [
            ("marka", v.value("Marka")), ("model", v.value("Model")), ("tip", v.value("Tip")),
            ("godina proizvodnje", v.value("Godina proizvodnje")), ("boja", v.value("Boja")),
            ("broj šasije", v.value("Broj šasije")), ("broj motora", v.value("Broj motora")),
            ("zapremina motora", v.value("Zapremina motora (cm³)").isEmpty ? "" : v.value("Zapremina motora (cm³)") + " cm³"),
            ("snaga motora", v.value("Snaga motora (kW)").isEmpty ? "" : v.value("Snaga motora (kW)") + " kW"),
            ("pogonsko gorivo", v.value("Pogonsko gorivo")), ("registarska oznaka", v.value("Registarska oznaka")),
            ("broj saobraćajne dozvole", v.value("Broj saobraćajne")), ("datum prve registracije", v.value("Datum prve registracije")),
        ]
        return pairs.filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }.joined(separator: "; ")
    }

    func intro(_ roles: [String: String], verb: String = "zaključen") -> [ContractTemplate.Block] {
        guard let t = template else { return [] }
        var b: [ContractTemplate.Block] = [.intro("\(verb) dana \(ContractText.date(date)) godine u mestu \(place.isEmpty ? "__________" : place), između:")]
        let persons = t.roles.filter { $0.kind == .person }
        for (i, r) in persons.enumerated() {
            b.append(.para("\(i + 1). \(person(r.key)) (u daljem tekstu: \(roles[r.key] ?? r.title))\(i < persons.count - 1 ? "," : ".")"))
            if i < persons.count - 1 { b.append(.center("i")) }
        }
        return b
    }

    func article(_ text: String) -> [ContractTemplate.Block] {
        articleCount += 1
        return [.article("Član \(articleCount)."), .para(text)]
    }

    /// Loans of 10.000 EUR or more must be notarized and paid through a bank account.
    /// ponytail: fixed rough rates (117 RSD, 1 USD = 1 EUR) to warn early; the notary applies the NBS rate.
    var loanNeedsNotary: Bool {
        guard template?.id == "loan", let n = Int(text("amount").filter(\.isNumber)) else { return false }
        return currency == "RSD" ? n >= 1_170_000 : n >= 10_000
    }

    /// Owner on the registration card differs from the seller: worth a look before signing.
    var ownerMismatch: String? {
        guard let id = template?.id, ["vehicle", "drive", "rental", "consign"].contains(id), let v = parties["vehicle"],
              let s = parties["seller"] ?? parties["owner"] else { return nil }
        let owner = v.value("JMBG / matični broj vlasnika")
        let company = companies["seller"] ?? companies["owner"]
        guard !owner.isEmpty, owner != s.personalNumber, owner != company?.mb else { return nil }
        let name = [v.value("Ime"), v.value("Prezime ili naziv")].filter { !$0.isEmpty }.joined(separator: " ")
        return "U saobraćajnoj je kao vlasnik upisan \(name.isEmpty ? "neko drugi" : name), a \(id == "drive" ? "ovlašćenje daje" : id == "rental" ? "davalac je" : id == "consign" ? "komitent je" : "prodavac je") \(s.fullName). Ako vozilo daje firma, upišite je kao stranu ugovora. Proverite ko je vlasnik pre potpisivanja."
    }

    var missingInputs: [String] {
        guard let t = template else { return [] }
        return t.inputs.filter { !$0.optional && $0.kind != .date && text($0.key).isEmpty }.map(\.label)
            + companies.values.filter { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }.map { _ in "Naziv firme" }
    }

    func pdf() throws -> Data {
        guard let t = template else { throw AppError("Šablon nije izabran.") }
        if t.id == "workorder", let n = Int(text("number")), n > UserDefaults.standard.integer(forKey: Self.workOrderKey) {
            UserDefaults.standard.set(n, forKey: Self.workOrderKey)
        }
        let signers = t.roles.filter(\.signs).map { r -> (String, String) in
            let name = parties[r.key]?.fullName ?? ""
            guard let c = companies[r.key] else { return (r.title, name) }
            return (r.title, "\(c.name), \(c.position.isEmpty ? "zastupnik" : c.position) \(name)")
        } + t.staff.map { ($0.title, text($0.input)) }
        return try Output.pdf(ContractText.render(t.body(self), signers: signers), margin: 64)
    }
}

// MARK: - Text and layout

enum ContractText {
    static func date(_ d: Date) -> String {
        d.formatted(Date.VerbatimFormatStyle(format: "\(day: .twoDigits).\(month: .twoDigits).\(year: .defaultDigits).", timeZone: .current, calendar: .current))
    }

    /// "5.000 EUR (slovima: pet hiljada evra)"
    static func amount(_ n: Int, currency: String) -> String {
        let digits = String(n), grouped = digits.reversed().enumerated()
            .reduce("") { $1.offset > 0 && $1.offset % 3 == 0 ? String($1.element) + "." + $0 : String($1.element) + $0 }
        let teen = (11...14).contains(n % 100), one = n % 10 == 1 && !teen, few = (2...4).contains(n % 10) && !teen
        let unit = switch currency {
        case "RSD": one ? "dinar" : "dinara"
        case "USD": one ? "američki dolar" : few ? "američka dolara" : "američkih dolara"
        default: one ? "evro" : "evra"
        }
        return "\(grouped) \(currency == "RSD" ? "dinara" : currency) (slovima: \(words(n)) \(unit))"
    }

    /// Serbian number words, up to 999.999.999.
    static func words(_ n: Int, feminine: Bool = false) -> String {
        if n == 0 { return "nula" }
        let ones = ["", "jedan", "dva", "tri", "četiri", "pet", "šest", "sedam", "osam", "devet"]
        let teens = ["deset", "jedanaest", "dvanaest", "trinaest", "četrnaest", "petnaest", "šesnaest", "sedamnaest", "osamnaest", "devetnaest"]
        let tens = ["", "", "dvadeset", "trideset", "četrdeset", "pedeset", "šezdeset", "sedamdeset", "osamdeset", "devedeset"]
        let hundreds = ["", "sto", "dvesta", "trista", "četiristo", "petsto", "šeststo", "sedamsto", "osamsto", "devetsto"]
        func below1000(_ x: Int, _ fem: Bool) -> [String] {
            var w: [String] = []
            if x / 100 > 0 { w.append(hundreds[x / 100]) }
            let r = x % 100
            if (10...19).contains(r) { w.append(teens[r - 10]); return w }
            if r / 10 > 0 { w.append(tens[r / 10]) }
            let u = r % 10
            if u > 0 { w.append(fem && u == 1 ? "jedna" : fem && u == 2 ? "dve" : ones[u]) }
            return w
        }
        func form(_ x: Int, _ one: String, _ few: String, _ many: String) -> String {
            if (11...14).contains(x % 100) { return many }
            return x % 10 == 1 ? one : (2...4).contains(x % 10) ? few : many
        }
        var parts: [String] = []
        let m = n / 1_000_000 % 1000, k = n / 1000 % 1000, rest = n % 1000
        if m > 0 { parts += below1000(m, false) + [form(m, "milion", "miliona", "miliona")] }
        if k == 1 { parts.append("hiljadu") } else if k > 0 { parts += below1000(k, true) + [form(k, "hiljada", "hiljade", "hiljada")] }
        parts += below1000(rest, feminine)
        return parts.joined(separator: " ")
    }

    /// Contract text in the script chosen in the app, with signature lines at the end.
    static func render(_ blocks: [ContractTemplate.Block], signers: [(String, String)]) -> NSAttributedString {
        let font = { (size: CGFloat, bold: Bool) -> NSFont in
            let f = NSFont(name: bold ? "TimesNewRomanPS-BoldMT" : "TimesNewRomanPSMT", size: size)
            return f ?? .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        }
        let out = NSMutableAttributedString()
        func add(_ s: String, size: CGFloat = 11.5, bold: Bool = false, align: NSTextAlignment = .justified, before: CGFloat = 0, after: CGFloat = 6) {
            let p = NSMutableParagraphStyle()
            p.alignment = align; p.paragraphSpacingBefore = before; p.paragraphSpacing = after; p.lineSpacing = 1.5
            out.append(NSAttributedString(string: t(s) + "\n", attributes: [.font: font(size, bold), .paragraphStyle: p, .foregroundColor: NSColor.black]))
        }
        var lastArticle: Int?
        for b in blocks {
            switch b {
            case .title(let s): add(s, size: 14, bold: true, align: .center, after: 4)
            case .intro(let s): add(s, align: .center, after: 14)
            case .article(let s): lastArticle = out.length; add(s, bold: true, align: .center, before: 8, after: 4)
            case .para(let s): add(s)
            case .center(let s): add(s, align: .center)
            case .field(let label, let value):
                // Label column on a tab stop; long values wrap under the value column
                let p = NSMutableParagraphStyle()
                p.tabStops = [NSTextTab(textAlignment: .left, location: 175)]
                p.headIndent = 175; p.paragraphSpacing = 3; p.lineSpacing = 1.5
                let line = NSMutableAttributedString(string: t(label) + ":\t", attributes: [.font: font(11, false), .foregroundColor: NSColor.darkGray, .paragraphStyle: p])
                line.append(NSAttributedString(string: t(value.isEmpty ? "____________________" : value) + "\n", attributes: [.font: font(11.5, true), .foregroundColor: NSColor.black, .paragraphStyle: p]))
                out.append(line)
            case .photo(let data):
                guard let data, let img = NSImage(data: data) else { break }
                let a = NSTextAttachment()
                a.image = img
                a.bounds = CGRect(x: 0, y: 0, width: 84, height: 84 * img.size.height / max(img.size.width, 1))
                let p = NSMutableParagraphStyle(); p.paragraphSpacing = 10
                let line = NSMutableAttributedString(attachment: a)
                line.append(NSAttributedString(string: "\n"))
                line.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: line.length))
                out.append(line)
            }
        }
        // Signatures: up to two columns, centered on tab stops
        let width = Output.pageSize.width - 2 * 64
        let p = NSMutableParagraphStyle()
        p.tabStops = signers.count > 1
            ? [NSTextTab(textAlignment: .center, location: width * 0.25), NSTextTab(textAlignment: .center, location: width * 0.75)]
            : [NSTextTab(textAlignment: .center, location: width * 0.75)]
        p.paragraphSpacingBefore = 0
        func row(_ cells: [String], bold: Bool = false, before: CGFloat = 0) {
            let q = p.mutableCopy() as! NSMutableParagraphStyle
            q.paragraphSpacingBefore = before
            out.append(NSAttributedString(string: cells.map { "\t" + t($0) }.joined() + "\n",
                                          attributes: [.font: font(11.5, bold), .paragraphStyle: q, .foregroundColor: NSColor.black]))
        }
        guard !signers.isEmpty else { return out }
        // The last article stays on the page with the signatures, so they never stand alone
        let start = lastArticle ?? out.length
        row(signers.map { $0.0.uppercased() }, bold: true, before: 34)
        row(signers.map { _ in "____________________________" }, before: 34)
        row(signers.map(\.1))
        out.addAttribute(Output.keepTogetherKey, value: true, range: NSRange(location: start, length: out.length - start))
        return out
    }
}

// MARK: - Screen

struct ContractView: View {
    /// true: "Obrasci za firme" (business templates); false: "Ugovori".
    var business = false
    @EnvironmentObject var monitor: CardMonitor
    @ObservedObject private var draft = ContractDraft.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showGuide = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let t = draft.template, t.business == business { wizard(t) } else { picker }
            }
            .padding(28).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showGuide) { OwnershipGuide() }
        .onAppear {
            // --demo-contract: opens the vehicle template with the demo card as seller (screenshots)
            if CommandLine.arguments.contains("--demo-contract"), draft.template == nil, let d = monitor.current {
                draft.start(ContractTemplate.vehicleSale); draft.take(d)
            }
        }
        .onChangeOf(monitor.state) { _, s in
            // each read ends in .read with the new card in `current`
            if draft.template != nil, case .read = s, let d = monitor.current, !draft.parties.values.contains(where: { $0.id == d.id }) {
                withAnimation(anim) { draft.take(d) }
            }
        }
    }

    private var anim: Animation? { reduceMotion ? nil : .easeOut(duration: 0.25) }

    // MARK: Template picker

    private var picker: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(t(business ? "Obrasci za firme" : "Ugovori")).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
                Text(t(business ? "Izaberite obrazac i ubacite ličnu kartu stranke. Podaci sa kartice se upisuju sami, a naziv firme i ime službenika se pamte za sledeći put."
                                : "Izaberite šablon, ubacite kartice i upišite iznos. Podaci sa kartica se upisuju sami, a ugovor je spreman za štampu."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(ContractDraft.ordered(business: business)) { tpl in
                    Button {
                        withAnimation(anim) {
                            draft.start(tpl)
                            if case .read = monitor.state, let d = monitor.current { draft.take(d) }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: tpl.symbol).font(.system(size: 20, weight: .regular)).foregroundStyle(Color.brand)
                                .frame(width: 40, height: 40).background(Circle().fill(Color.brand.opacity(0.1)))
                            Text(t(tpl.title)).font(.headline)
                            Text(t(tpl.summary)).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            HStack(spacing: 4) {
                                ForEach(tpl.roles, id: \.key) { r in
                                    Image(systemName: r.kind == .vehicle ? "car" : "person.text.rectangle")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Text(t(tpl.roles.count == 1 ? "1 kartica" : "\(tpl.roles.count) kartice")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
            OwnTemplates(contract: !business)
            Text(t(business ? "Obrasci su opšti. Proverite sa knjigovođom ili pravnikom da li vaša delatnost traži još neki podatak." : "Šabloni su opšti. Posebne dogovore (plaćanje na rate, kapara, garancija) dopišite rukom ili se posavetujte sa pravnikom."))
                .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Wizard

    @ViewBuilder private func wizard(_ tpl: ContractTemplate) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Button { withAnimation(anim) { draft.templateID = nil } } label: { Label(t("Šabloni"), systemImage: "chevron.left") }
                .buttonStyle(.plain).foregroundStyle(Color.brand)
                .help(t("Nazad na spisak šablona. Upisani podaci ostaju dok ne počnete nov ugovor."))
            Spacer()
            if !draft.parties.isEmpty {
                Button(t(tpl.business ? "Novi obrazac" : "Novi ugovor")) { withAnimation(anim) { draft.start(tpl) } }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        Text(t(tpl.title)).font(.system(size: 26, weight: .semibold)).tracking(-0.3)
        stepper(tpl)
        if let r = draft.missingRole(tpl) { capture(r) }
        if let n = draft.notice {
            Label(t(n), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                .fixedSize(horizontal: false, vertical: true).transition(.opacity)
        }
        let filled = tpl.roles.filter { draft.parties[$0.key] != nil }
        if !filled.isEmpty {
            VStack(spacing: 8) {
                ForEach(filled, id: \.key) { r in partyCard(tpl, r, draft.parties[r.key]!) }
            }
        }
        if let w = draft.ownerMismatch {
            Label(t(w), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        if draft.missingRole(tpl) == nil { details(tpl) }
    }

    /// Party nodes, then "Detalji". Done nodes are green, the current one is highlighted.
    private func stepper(_ tpl: ContractTemplate) -> some View {
        let current = draft.missingRole(tpl)?.key ?? "details"
        let nodes = tpl.roles.map { ($0.key, $0.title, $0.kind == .vehicle ? "car.side" : "person.fill") } + [("details", "Detalji", "square.and.pencil")]
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { i, n in
                let done = n.0 == "details" ? false : draft.parties[n.0] != nil
                let active = n.0 == current
                VStack(spacing: 6) {
                    ZStack {
                        Circle().fill(done ? Color.green : active ? Color.brand.opacity(0.12) : Color.clear)
                        Circle().strokeBorder(done ? Color.green : active ? Color.brand : Color.secondary.opacity(0.3), lineWidth: 1.5)
                        Image(systemName: done ? "checkmark" : n.2)
                            .font(.system(size: 14, weight: done ? .bold : .regular))
                            .foregroundStyle(done ? Color.white : active ? Color.brand : Color.secondary)
                            .replaceTransition()
                    }
                    .frame(width: 38, height: 38)
                    Text(t(n.1)).font(.caption.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? .primary : .secondary).fixedSize()
                }
                .frame(width: 84)
                if i < nodes.count - 1 {
                    Capsule().fill(done ? Color.green : Color.secondary.opacity(0.25)).frame(height: 2)
                        .padding(.top, 18).frame(maxWidth: .infinity)
                }
            }
        }
        .animation(anim, value: draft.parties.count)
    }

    /// Big prompt for the next card, the same look as the reader screen.
    /// The card in the reader was already taken for a party: the next card waits until it is out.
    private var removeFirst: ContractTemplate.Role? {
        guard case .read = monitor.state, let c = monitor.current, let t = draft.template else { return nil }
        return t.roles.first { draft.parties[$0.key]?.id == c.id }
    }

    @ViewBuilder private func capture(_ r: ContractTemplate.Role) -> some View {
        VStack(spacing: 12) {
            if case .reading(let step) = monitor.state {
                ReadingProgress(step: step).padding(-40)
            } else if let done = removeFirst {
                Image(systemName: "eject")
                    .font(.system(size: 38, weight: .light)).foregroundStyle(.orange)
                    .pulseEffect(!reduceMotion)
                    .frame(width: 96, height: 96).background(Circle().fill(Color.orange.opacity(0.12)))
                Text(t("Izvadite karticu: \(done.title.lowercased())")).font(.title3.weight(.semibold))
                Text(t("Upisana je. Kada je izvadite, ubacite \(r.kind == .vehicle ? "saobraćajnu dozvolu" : "ličnu kartu: " + r.title.lowercased())."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            } else if case .failed(let msg) = monitor.state {
                Image(systemName: "xmark.octagon").font(.system(size: 38, weight: .light)).foregroundStyle(.red)
                    .frame(width: 96, height: 96).background(Circle().fill(Color.red.opacity(0.1)))
                Text(t("Čitanje nije uspelo")).font(.title3.weight(.semibold))
                Text(t(msg)).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                Button(t("Pokušaj ponovo")) { monitor.readNow() }.buttonStyle(SoftButtonStyle(prominent: true)).padding(.top, 4)
            } else if case .unreadableCard = monitor.state {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 38, weight: .light)).foregroundStyle(.orange)
                    .frame(width: 96, height: 96).background(Circle().fill(Color.orange.opacity(0.12)))
                Text(t("Kartica ne odgovara")).font(.title3.weight(.semibold))
                Text(t("Izvadite karticu, proverite da je okrenuta čipom prema čitaču i ubacite je ponovo."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            } else {
                Image(systemName: r.kind == .vehicle ? "car.side" : "person.text.rectangle")
                    .font(.system(size: 40, weight: .light)).foregroundStyle(Color.brand)
                    .pulseEffect(!reduceMotion)
                    .frame(width: 96, height: 96).background(Circle().fill(Color.brand.opacity(0.1)))
                Text(t(r.kind == .vehicle ? "Ubacite saobraćajnu dozvolu" : "Ubacite ličnu kartu: \(r.title.lowercased())"))
                    .font(.title3.weight(.semibold))
                Text(t("Čitanje počinje samo. Kartice mogu i drugim redom: aplikacija sama prepoznaje ličnu kartu i saobraćajnu."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                if case .read = monitor.state, let d = monitor.current, !draft.parties.values.contains(where: { $0.id == d.id }) {
                    Button(t("Upiši karticu koja je u čitaču")) { withAnimation(anim) { draft.take(d) } }
                        .buttonStyle(SoftButtonStyle()).padding(.top, 4)
                        .help(t("Upisuje osobu sa kartice koja je već u čitaču."))
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.03)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [6, 4])))
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
        .animation(anim, value: monitor.state)
        .id(r.key)
    }

    private func partyCard(_ tpl: ContractTemplate, _ r: ContractTemplate.Role, _ d: CardDocument) -> some View {
        VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 12) {
            Group {
                if let p = d.photo, let img = NSImage(data: p) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: d.kind.symbol).font(.title3).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary.opacity(0.4))
                }
            }
            .frame(width: 36, height: 48).clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 2) {
                Text(t(r.title.uppercased())).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                if d.kind == .vehicle {
                    Text(t([d.value("Marka"), d.value("Model")].filter { !$0.isEmpty }.joined(separator: " "))).font(.body.weight(.medium))
                    Text(t([d.value("Registarska oznaka"), d.value("Broj šasije")].filter { !$0.isEmpty }.joined(separator: " · ")))
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                } else {
                    Text(t(d.fullName)).font(.body.weight(.medium))
                    Text(t(d.personalNumber)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if r.kind == .person && tpl.allowsCompany {
                Toggle(t("Zastupa firmu"), isOn: Binding(get: { draft.companies[r.key] != nil },
                                                         set: { on in withAnimation(anim) { draft.companies[r.key] = on ? Company() : nil } }))
                    .toggleStyle(.checkbox).font(.callout)
                    .help(t("Ugovornu stranu predstavlja firma ili preduzetnik. Lična karta je zastupnikova; upišite podatke firme."))
            }
            Button(t("Promeni")) { withAnimation(anim) { draft.parties[r.key] = nil; draft.companies[r.key] = nil; draft.notice = nil } }
                .buttonStyle(.plain).foregroundStyle(.secondary).font(.callout)
                .help(t("Uklanja ovu osobu, da biste ubacili drugu karticu."))
        }
        if draft.companies[r.key] != nil { companyFields(r.key) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.panelFill))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.separator.opacity(0.6), lineWidth: 0.5))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Company data typed for a party; PIB and MB are checked as they are typed.
    private func companyFields(_ key: String) -> some View {
        let c = Binding(get: { draft.companies[key] ?? Company() }, set: { draft.companies[key] = $0 })
        let pib = c.wrappedValue.pib, mb = c.wrappedValue.mb
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text(t("Naziv firme")).foregroundStyle(.secondary)
                TextField(t("npr. Primer d.o.o. Beograd"), text: c.name).textFieldStyle(.roundedBorder)
            }
            GridRow {
                Text(t("Sedište")).foregroundStyle(.secondary)
                TextField(t("npr. Beograd, Knez Mihailova 1"), text: c.address).textFieldStyle(.roundedBorder)
            }
            GridRow {
                Text(t("PIB")).foregroundStyle(.secondary)
                HStack {
                    TextField(t("9 cifara"), text: c.pib).textFieldStyle(.roundedBorder).frame(width: 130)
                    if !pib.isEmpty && !Company.validPIB(pib) { Text(t("PIB nije ispravan")).font(.caption).foregroundStyle(.orange) }
                }
            }
            GridRow {
                Text(t("Matični broj")).foregroundStyle(.secondary)
                HStack {
                    TextField(t("8 cifara"), text: c.mb).textFieldStyle(.roundedBorder).frame(width: 130)
                    if !mb.isEmpty && !Company.validMB(mb) { Text(t("Matični broj ima 8 cifara")).font(.caption).foregroundStyle(.orange) }
                }
            }
            GridRow {
                Text(t("Zastupnik je")).foregroundStyle(.secondary)
                TextField(t("npr. direktor"), text: c.position).textFieldStyle(.roundedBorder).frame(width: 200)
                    .help(t("Funkcija osobe čija je lična karta ubačena: direktor, preduzetnik, punomoćnik."))
            }
        }
        .font(.callout)
        .padding(.leading, 48)
        .transition(.opacity)
    }

    // MARK: Details and output

    @ViewBuilder private func details(_ tpl: ContractTemplate) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("Detalji")).font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(tpl.inputs, id: \.key) { input in
                    GridRow {
                        Text(t(input.label + (input.optional ? " (nije obavezno)" : ""))).foregroundStyle(.secondary)
                        field(input)
                    }
                }
                if tpl.hasAmount {
                    GridRow {
                        Text(t("Valuta")).foregroundStyle(.secondary)
                        Picker("", selection: $draft.currency) { Text("EUR").tag("EUR"); Text("RSD").tag("RSD"); Text("USD").tag("USD") }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                            .help(t("Valuta svih iznosa u ugovoru. Iznos se piše i slovima."))
                    }
                }
                GridRow {
                    Text(t(tpl.business ? "Mesto" : "Mesto zaključenja")).foregroundStyle(.secondary)
                    // Typed by the user: remembered for the next contract
                    TextField(t("npr. Beograd"), text: Binding(get: { draft.place }, set: {
                        draft.place = $0; UserDefaults.standard.set($0, forKey: "contractPlace")
                    })).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                        .help(t("Mesto zaključenja ugovora. Pamti se za sledeći ugovor."))
                }
                GridRow {
                    Text(t("Datum")).foregroundStyle(.secondary)
                    DatePicker("", selection: $draft.date, displayedComponents: .date).labelsHidden().fixedSize()
                        .help(t("Datum zaključenja ugovora."))
                }
            }
            let missing = draft.missingInputs
            HStack(spacing: 8) {
                Button { if let d = try? draft.pdf() { Output.print(pdf: d, copies: tpl.copies) } } label: {
                    Label(t(tpl.copies > 1 ? "Štampaj (\(tpl.copies) primerka)" : "Štampaj"), systemImage: "printer")
                }
                .buttonStyle(SoftButtonStyle(prominent: true))
                .help(t("Štampa ugovor u potrebnom broju primeraka."))
                Button { if let d = try? draft.pdf() { Output.save(d, name: fileName(tpl), type: "pdf") } } label: {
                    Label(t("Sačuvaj PDF"), systemImage: "arrow.down.doc")
                }
                .buttonStyle(SoftButtonStyle())
                .help(t("Čuva ugovor kao PDF, na primer za elektronski potpis."))
                Button { preview(tpl) } label: { Label(t("Pregled"), systemImage: "eye") }.buttonStyle(SoftButtonStyle())
                    .help(t("Otvara ugovor u programu Preview, pre štampe."))
            }
            .disabled(!missing.isEmpty)
            .padding(.top, 6)
            if !missing.isEmpty {
                Text(t("Upišite: " + missing.joined(separator: ", ").lowercased())).font(.callout).foregroundStyle(.secondary)
            }
            if draft.loanNeedsNotary {
                Label(t("Ovaj iznos traži javnog beležnika: ugovor se zaključuje kod njega (solemnizacija), a novac se uplaćuje na račun. Ugovor je zato napisan sa uplatom na račun."),
                      systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let note = tpl.note {
                Label(t(note), systemImage: "info.circle").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if tpl.id == "vehicle" {
                Button { showGuide = true } label: { Label(t("Promena vlasnika: korak po korak"), systemImage: "list.number") }
                    .buttonStyle(SoftButtonStyle())
                    .help(t("Šta prodavac i kupac rade posle potpisivanja: overa, porez, osiguranje i MUP."))
            }
            Text(t("Sačuvan PDF možete i elektronski potpisati u „Potpiši dokument“."))
                .font(.caption).foregroundStyle(.tertiary)
        }
        .transition(.opacity)
    }

    @ViewBuilder private func field(_ input: ContractTemplate.Input) -> some View {
        let text = Binding(get: { draft.values[input.key, default: ""] }, set: {
            draft.values[input.key] = $0
            if input.remember, let tpl = draft.template { UserDefaults.standard.set($0, forKey: ContractDraft.rememberKey(tpl, input)) }
        })
        switch input.kind {
        case .choice(let options):
            Picker("", selection: text) { ForEach(options, id: \.self) { Text(t($0)).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
        case .text:
            TextField(t(input.placeholder), text: text).textFieldStyle(.roundedBorder).frame(maxWidth: 420)
                .help(t(input.remember ? "Pamti se za sledeći obrazac." : input.label))
        case .longText:
            TextField(t(input.placeholder), text: text, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder).frame(maxWidth: 420)
        case .amount:
            HStack(spacing: 8) {
                TextField(t(input.placeholder), text: text).textFieldStyle(.roundedBorder).frame(width: 140)
                    .onChangeOf(text.wrappedValue) { _, v in
                        let d = String(v.filter(\.isNumber).prefix(9))
                        if d != v { text.wrappedValue = d }
                    }
                if let n = Int(text.wrappedValue), n > 0 {
                    Text(t(ContractText.words(n))).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        case .date:
            DatePicker("", selection: Binding(get: { draft.dates[input.key] ?? Date() }, set: { draft.dates[input.key] = $0 }),
                       displayedComponents: .date).labelsHidden().fixedSize()
        }
    }

    private func fileName(_ tpl: ContractTemplate) -> String {
        let base = tpl.title.lowercased().applyingTransform(.stripDiacritics, reverse: false)?.replacingOccurrences(of: " ", with: "-") ?? "ugovor"
        let who = draft.parties.values.first { $0.kind != .vehicle }?.surname.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false)?.lowercased() ?? ""
        return who.isEmpty ? base : "\(base)-\(who)"
    }

    private func preview(_ tpl: ContractTemplate) {
        guard let d = try? draft.pdf() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(tpl) + "-pregled.pdf")
        try? d.write(to: url)
        NSWorkspace.shared.open(url)
    }
}
