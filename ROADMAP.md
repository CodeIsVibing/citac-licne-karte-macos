# Roadmap

## Ime: eIsprava (odluka 06.12.2026, urađeno u v2.32.0)

Do v2.31 aplikacija se zvala „Čitač lične karte“. Promenjeno je sve što korisnik vidi: ime i folder aplikacije (`/Applications/eIsprava.app`), izvršni fajl (`eIsprava`), zip u release-u (`eIsprava-X.Y.Z.zip`), pomoćni proces za otvaranje pri ubacivanju kartice (`eisprava-card-watcher`, LaunchAgent `rs.eisprava.card-watcher`), folderi podataka (`~/Library/Application Support/eIsprava` i `eIsprava drajver`), poruke, README, Worker (`APP`, stranica „Moja licenca“, `FROM`).

Namerno ostaje staro:
- **Bundle ID `rs.codeisvibing.citac-licne-karte`** i ID drajvera `….token`: od njih zavise dozvola za Pristupačnost (⌃⌥V), obaveštenja, keychain (Safari) i podešavanja. Nova vrednost bi korisniku obrisala sve to.
- **Otisak računara za licencu** (`"citac-licne-karte:" + UUID`): promena bi svakom korisniku dala novu probu i odvezala ključeve.
- **GitHub repo preimenovan 06.12.2026 u `CodeIsVibing/eisprava-macos`** (od v2.32.2 u kodu). Starije verzije i dalje traže `citac-licne-karte-macos`; provereno 06.12.2026 da GitHub preusmerava API (`releases/latest`), raw `install.sh` i preuzimanje zip-a. **Nikad ne praviti novi repo sa starim imenom**: to bi prekinulo preusmerenje i ažuriranje svih starijih instalacija. Lokalni folder projekta zadržava staro ime.
- **Adresa Worker-a `citac-licne-karte-kontakt…workers.dev`**: ugrađena u instalirane verzije. Prelazak na sopstveni domen (npr. eisprava.rs) zajedno sa stranicom za kupovinu.
- **Swift target `CitacLicneKarte`** i `CitacToken.appex`: unutrašnji nazivi, korisnik ih ne vidi.

Prelaz sa stare verzije: `install.sh` briše `/Applications/Čitač lične karte.app` i stari LaunchAgent. Kada ažuriranje pokrene stara verzija iz aplikacije, na staroj putanji ostaje link ka novoj, jer stara verzija posle ažuriranja otvara baš tu putanju; nova aplikacija briše link pri prvom pokretanju (`LegacyApp`). Folder podataka se premešta pri prvom pokretanju; ako premeštanje ne uspe, koristi se stari folder. Ikonica stare aplikacije u Dock-u ostaje kao „?“ i treba je zameniti ručno.

Distribucija ostaje preko GitHub-a i Terminala, sa ad-hoc potpisom. Apple Developer članstvo se ne koristi.

## Gotovo u v2.0.0

- Mac aplikacija (SwiftUI, universal) sa automatskim čitanjem kartice i prikazom koraka.
- Lična karta (Apollo, Gemalto, nove kartice, stranci, dozvola za boravak) i zdravstvena knjižica.
- Štampa i PDF, ćirilica ili latinica.
- Lista očitanih i izvoz u CSV za Excel.
- Provera i podešavanje Firefox-a za eUpravu jednim klikom.
- Promena PIN-a.
- Provera nove verzije i ažuriranje jednim klikom.

## Faza 3: prijava u Safari-ju, Chrome-u i Brave-u (CryptoTokenKit), urađeno u v2.1.0

Cilj: lična karta radi u svim pregledačima, bez Firefox-a, preko sistemskog drajvera za karticu (CryptoTokenKit ekstenzija u aplikaciji).

**Provereno 29.11.2026:** ad-hoc potpisana ekstenzija tipa `com.apple.ctk-tokens` se registruje (`pluginkit`) i macOS je prikazuje pod „SmartCard Drivers“ (`system_profiler SPSmartCardsDataType`). Plaćen nalog nije potreban. Ekstenzija mora biti sandboxed, sa `com.apple.security.smartcard` pravom.

Plan, po uzoru na srb-id-pkcs11 (`src/smart-card/Card.zig`):

1. `TKSmartCardTokenDriver` prepoznaje karticu po ATR-u (Gemalto ATR-ovi iz `Card.swift`).
2. Token čita sertifikate: izbor PKCS#15 aplikacije (`A0 00 00 00 63 50 4B 43 53 2D 31 35`), fajlovi `71 02` i `71 03`, zlib posle 6 bajtova zaglavlja.
3. Za svaki sertifikat objaviti `TKTokenKeychainCertificate` i `TKTokenKeychainKey` (RSA, auth i sign).
4. PIN: `TKTokenSession` traži PIN preko sistemskog dijaloga, VERIFY `00 20 00 80` sa PIN-om dopunjenim nulama na 8 bajtova.
5. Potpis: MSE SET `00 22 41 B6` (`80 01 <alg> 84 02 <ključ>`), pa PSO `00 2A 9E <p2>` sa Le 256. Identifikatori ključeva se čitaju iz PKCS#15 indeksa, kao u srb-id-pkcs11.
6. Test: TLS prijava na eid.gov.rs u Safari-ju sa pravom karticom.

Stanje 29.11.2026: drajver radi do koraka 3 na pravoj kartici (`security list-smartcards` i `sc_auth identities` vide token i identitet). Korak 6, prava prijava sa PIN-om u Safari-ju, čeka test korisnika.

Važno: `NSExtensionPrincipalClass` ne sme biti u Info.plist ekstenzije. Sa njim ctkd pokrene ekstenziju, ali nikad ne pozove `createToken` („cannot handle token“).

Nova kartica (ATR "SCE 8.0-C2V0") ima samo jedan sertifikat (7102, autentifikacija) i jedan ključ (6005).

## Prodaja i licenca (odluke od 01.12.2026; licenca i proba urađeni u v2.21.0)

- Jedna aplikacija za sve. Plaćene funkcije otključava licencni ključ; nema posebnih verzija programa.
- **30 dana besplatno**, sa svim funkcijama, bez kartice za plaćanje. Obavezno za svakog novog korisnika.
- Posle probe besplatno zauvek ostaju čitanje, prikaz, štampa i PDF. Aplikacija nikome ne prestaje da radi usred posla.
- **Paketi i cene (odobreno 02.12.2026):**

  | Paket | Cena | Sadrži |
  |---|---|---|
  | Besplatno | 0, zauvek | čitanje svih kartica, prikaz, štampa, PDF, kopiranje |
  | Lični | 1.990 din godišnje, 1 računar | + prijava na eUpravu jednim klikom, potpis dokumenata sa pečatom, provera potpisa, ugovori, PIN i podsetnik pred istek sertifikata |
  | Poslovni | 5.990 din godišnje po računaru | + štampa odmah po čitanju kartice, prijava gosta (eTurista), potpis više dokumenata odjednom, lista očitanih i izvoz u Excel, račun na firmu (eFaktura) |

  Popust na količinu (Poslovni): 3 do 4 Mac-a 10%, 5 do 9 Mac-ova 20%, 10 i više 30%.
- **Email sa ključevima posle kupovine:** šablon je gotov (`worker/src/license-email.js`): jedan email, ključevi grupisani po paketu, uz opis šta paket sadrži, uputstvo za aktivaciju i pregled porudžbine sa popustom. Umesto spiska funkcija, svaki paket ima dugme ka stranici o paketima. Naslov: „<ime> · Vaši licencni ključevi“. Probni primerak: zaštićena ruta `/licenca-pregled` (ključ u ~/Documents/kredencijali). Pre prodaje: slanje sa QoC domena (Cloudflare Email Sending), ne sa dynamiczenpath.com.
- Za vreme testiranja sve ostaje javno (odluka 01.12.2026). Pre naplate: izvorni kod u novi privatni repozitorijum. Postojeći javni repozitorijum ostaje za gotove verzije i `install.sh`, jer instalirane aplikacije proveravaju ažuriranja baš tamo (GitHub API bez prijave ne vidi privatne repozitorijume).
- **Automatsko godišnje produženje (pitanje 06.12.2026):** tehnički moguće ako Raiffeisen u ugovoru o internet prodaji odobri čuvanje kartice (tokenizacija) i naplatu koju pokreće prodavac (merchant initiated, recurring). Javna dokumentacija Raiffeisen Srbije to ne opisuje, pa se potvrđuje u razgovoru sa bankom. Uz to: jasan pristanak kupca pri prvoj kupovini, obaveštenje mejlom pre svake naplate i otkazivanje jednim klikom na „Moja licenca“. Rezerva bez banke: podsetnik 30 i 7 dana pre isteka sa linkom za plaćanje.
- Naplata: Raiffeisen banka, internet plaćanje karticama (korisnik ima poslovni račun, nabavlja ugovor i tehničku dokumentaciju). Za sada prodaja samo u Srbiji, u dinarima. Prodavac: Queen of Compass (paušalac), podaci QoC na stranici i računima. Stranica za kupovinu u početku na QoC domenu.
- Sve automatski (Cloudflare Worker): cena sa popustom na količinu se računa pre plaćanja, posle uplate se šalje licencni ključ, fiskalni račun i po potrebi eFaktura. Godišnja pretplata preko ponavljajućeg plaćanja sačuvanom karticom (Raiffeisen to navodi među funkcijama; potvrditi u ugovoru sa bankom) ili, rezervno, podsetnik sa linkom za plaćanje pred istek.
- **Zaštita probe (v2.23.0):** početak probe čuva server po Mac-u, pa ponovna instalacija, brisanje podešavanja i „Ukloni aplikaciju“ ne daju novu probu. Bez ijednog odgovora servera proba traje 2 dana (lokalno, može se obnoviti brisanjem podešavanja na Mac-u koji nikad ne dođe do servera; prihvaćeno). Vreme se ne vraća ispod poslednjeg odgovora servera. Novi Mac dobija novu probu (namerno, proba je po Mac-u).
- **Uklanjanje aplikacije (v2.23.0):** `POST /licenca/obrisi` oslobađa ključ, označava Mac kao uklonjen (`removed` u `/licenca/uredjaji`) i šalje obaveštenje na adresu TO. Potvrda kupcu na njegovu adresu čeka Email Sending sa QoC domena (Email Routing šalje samo na verifikovanu adresu).
- Povraćaj novca ne postoji: zamenjuje ga 30 dana probe, a pretplata se može otkazati pre isteka probe.
- **Licenca u aplikaciji (v2.21.0):** Worker (`worker/src/license.js`, KV `LICENSES`) beleži prvi dan probe po Mac-u (otisak IOPlatformUUID), aktivira i odjavljuje ključeve (jedan ključ, jedan Mac) i vraća odgovor potpisan Ed25519 ključem; aplikacija ga proverava ugrađenim javnim ključem, pa radi i bez interneta, a proverava se jednom dnevno. Privatni ključ i admin ključ su u ~/Documents/kredencijali (`Citac-licne-karte-licenca-privatni-kljuc.pem`, `Citac-licne-karte-worker-admin-kljuc`). Pregled svih Mac-ova (prvi dan probe, poslednje javljanje, model, macOS, verzija, paket, proba u toku ili istekla): `POST /licenca/uredjaji` sa istim zaglavljem `x-admin-key` (od v2.22.0). Do izrade naplate ključevi se izdaju ručno: `POST /licenca/izdaj` sa zaglavljem `x-admin-key` i telom `{"pkg":"licni"|"poslovni","count":1,"send":true}` (send šalje email sa ključevima vlasniku).
- Sistemski drajver za prijavu (Safari, Chrome, Brave) ostaje besplatan i posle probe: ekstenzija je u sandbox-u i ne vidi licencu aplikacije bez App Group-a, koji ad-hoc potpis ne garantuje.

### TODO za prodaju

- **Objasniti korisniku kako radi fiskalizacija preko odobrenog ESIR-a** (virtuelni PFR Poreske uprave, ESIR sa API-jem, šta se dešava pri svakoj prodaji), pre nego što se pravi.

- **Fiskalni račun za svaku prodaju građanima**, elektronski, poslat mejlom. Sopstveni ESIR bi morao da prođe odobrenje Poreske uprave; jednostavnije je odobreni ESIR sa API-jem (na primer po računu, uz virtuelni PFR Poreske uprave). Razdvojiti fizička lica (fiskalni račun) i firme/preduzetnike (račun sa PIB-om kupca i eFaktura). Šemu potvrditi sa knjigovođom.
- **eFaktura (SEF) automatski za firme** preko SEF API-ja (API ključ iz SEF naloga QoC).
- **Stranica sa opisom paketa** (sekcije `#paket-licni` i `#paket-poslovni`): na nju vode dugmad „Šta sadrži paket …“ iz emaila sa ključevima. Adresa je u `worker/src/license-email.js` (`PACKAGES_URL`), sada privremeno queenofcompass.com/eisprava/.
- **Stranica za kupovinu** sa uslovima korišćenja, politikom privatnosti i pravilima o povraćaju novca (banka to traži pre odobrenja internet prodaje).
- **Stranica za kupce „Moja licenca“: urađeno u v2.27.0** (GET /licenca na Worker-u): pregled ključa i oslobađanje ključa sa Mac-a. Ključ je dokaz vlasništva, kao u aplikaciji. **Promena email adrese naloga čeka slanje mejla kupcima:** Email Routing (`send_email`) šalje samo na proverenu adresu (TO). Treba Cloudflare Email Service (slanje na bilo koju adresu) ili drugi servis; isto treba i za automatsko slanje ključeva posle kupovine.
- **Adresa za podršku kupcima:** verovatno `<ime-aplikacije>@<qoc domen>`, zavisi od konačnog imena.


## Zaštita programa i imena (TODO, 06.12.2026)

Redosled je bitan: domeni i ugovor o pravima pre prve prodaje, žig pre veće reklame.

1. **Domeni eisprava.rs i eisprava.com** (oba slobodna 06.12.2026). Registrovati odmah, pre nego što ime ode u javnost. Jedan registrar za sve (vidi odluku za Venitia domene).
2. **Ko je vlasnik programa.** Kod piše Bojan lično, a prodavac je Queen of Compass (Irena, paušal). Bez pisanog ugovora autorska prava ostaju autoru, pa QoC prodaje tuđi program. Pre prve prodaje: ugovor o licenci (ili prenosu imovinskih autorskih prava) između autora i QoC, sa podelom prihoda i pravom na buduće verzije (Windows, Android).
3. **Žig „eIsprava“** kod Zavoda za intelektualnu svojinu RS: verbalni znak, a kad bude logo i kombinovani. Klase 9 (softver) i 42 (softver kao usluga, razvoj), po potrebi 35. Pre prijave pretraga baze žigova Zavoda i WIPO Global Brand Database, i provera da ime ne liči na državne servise tako da izazove zabunu (eUprava, eID). Takse proveriti u važećoj tarifi Zavoda. Za tržišta van Srbije kasnije međunarodna prijava (Madridski sistem).
4. **Autorsko pravo** nastaje samim stvaranjem programa. Dodatni dokaz datuma: deponovanje kod Zavoda (evidencija autorskih dela) ili datirani git tagovi i GitHub release-ovi, koji već postoje.
5. **Izvorni kod u privatni repozitorijum** pre naplate (vidi „Prodaja i licenca“).
6. **Uslovi korišćenja (licencni ugovor za kupce):** zabrana dekompajliranja i deljenja ključeva, ograničenje odgovornosti (nije zvanični softver MUP-a ni RFZO-a, ugovori i obrasci su šabloni, nisu pravni savet), pravo na prestanak licence pri zloupotrebi. Isti tekst i na stranici za kupovinu.
7. **Tuđe licence:** Baš Čelik (MIT) i srb-id-pkcs11 (javno dobro) ostaju navedeni u aplikaciji i u LICENSE-THIRD-PARTY.txt.
8. **Advokat:** potvrditi da su zamena za SmartBox (ePorezi) i čitanje protokola kartica dozvoljeni kao interoperabilnost, i pregledati uslove korišćenja i ugovor autor–QoC.

## Šifra delatnosti (odluka čeka knjigovođu, 06.12.2026)

- Prodaja licenci sopstvenog programa je **58.29 Izdavanje ostalog softvera**. 62.01 (od 2027. 62.10) je programiranje po narudžbini za klijente, što ovde nije slučaj.
- U APR se upisuje samo pretežna delatnost. Ostale delatnosti se obavljaju i bez upisa, osim onih za koje zakon traži dozvolu. QoC zato ne mora odmah da menja ništa u APR-u.
- Pretežna delatnost QoC je 74.10 i od nje zavisi paušal. Ako prodaja programa postane glavni prihod, menja se pretežna delatnost na 58.29, a sa njom i iznos paušala. Ovo proceniti sa knjigovođom pre početka prodaje.
- Od 1.1.2027. važi nova klasifikacija (KD 2025, Uredba „Sl. glasnik RS“ 91/2026). APR sam usklađuje šifre bez zahteva i naknade. U januaru 2027. proveriti u APR-u koja je nova šifra dodeljena umesto 74.10.

## YouTube kanal eIsprava (TODO, 06.12.2026)

Kanal sa uputstvima, da se korisnici snađu bez pitanja. Svi snimci ekrana idu iz `--demo` režima (izmišljeni podaci), nikad sa prave kartice.

- **Dugi videi (5 do 15 min):**
  - Instalacija i prvo pokretanje (Terminal, lozinka, prva kartica).
  - Pregled cele aplikacije za 10 minuta.
  - Paketi: šta daje Besplatno, šta Lični, šta Poslovni, i kome šta treba.
  - Po jedan video za svaku sekciju: Kartica u čitaču, Promena PIN-a, Potpis u oblaku, Prijava na portale (eUprava, ePorezi bez SmartBox-a), Ugovori, Proveri potpis, Potpiši dokument, Obrasci za firme, Prijava gosta (eTurista), Upiši u formu, Evidencija vozila (radni nalog, podsetnik za registraciju), Evidencija članova (članarina, dolasci), Podešavanja > Podaci (rezervna kopija, dnevnik), Licenca.
  - Po branši: teretane i klubovi, hoteli i apartmani, rent-a-car, auto servisi i placevi, menjačnice i AML obveznici, knjigovođe.
- **Kratki videi (15 do 60 s, 9:16):** jedna funkcija ili jedan savet po videu (kopiranje JMBG-a klikom, štampa odmah po čitanju, ⌃⌥V, potpis PDF-a za 10 sekundi, podsetnik za istek lične karte). Isti snimci idu i na Instagram i TikTok (skill `reels-creator`).
- **Povezivanje:** link ka videu iz aplikacije (vodič „Šta mi treba?“, `.help` tekstovi), sa stranice za kupovinu i iz emaila sa ključevima.

## Pronalaženje kupaca (TODO, 06.12.2026, pravno ograničeno)

Ideja korisnika: sistem koji svakog dana uzima nove firme iz javnih registara i šalje im ponudu emailom.

- **Pravno ograničenje:** Zakon o elektronskoj trgovini traži prethodni pristanak primaoca za komercijalne poruke emailom (kazna do 100.000 din za pravno lice, 20.000 za preduzetnika; vidi istraživanje u projektu Find Me Clients). Automatsko slanje ponude bez pristanka zato ne ide. Preduzetnici su fizička lica, pa je i njihov email zaštićen ZZPL-om.
- **Javni registri:** masovno preuzimanje podataka sa APR pretrage može da krši uslove korišćenja. Proveriti otvorene podatke (data.gov.rs) i plaćene APR usluge za spisak novoosnovanih firmi.
- **Dozvoljena verzija (predlog, čeka odluku):** dnevni spisak novih firmi po branšama kojima aplikacija koristi; prvi kontakt telefonom, ponuda emailom tek uz pristanak (isti tok kao Find Me Clients, websites/web-aps/find-me-clients). Uz to kanali bez pristanka po zakonu: YouTube, oglasi, SEO stranica, saradnja sa knjigovođama (oni osnivaju firme i preporučuju programe), uz proviziju po prodatoj licenci.
- **Ne mešati sa slanjem mejlova kupcima** (ključevi posle kupovine, promena email adrese): to su transakcioni mejlovi i za njih treba servis za slanje sa QoC domena, vidi „TODO za prodaju“.

## TODO

- **Promena vlasnika licence (dogovoreno 01.12.2026):** nalog je email adresa, licence (broj Mac-ova) pripadaju nalogu. Prenos licence na drugi Mac radi korisnik sam (odjava starog Mac-a). Promena email adrese naloga uz potvrdu sa obe adrese, na web stranici za kupce, ne u aplikaciji. Popust na količinu se računa po nalogu. Pravi se zajedno sa licencama.
- **Odluka (01.12.2026): lista očitanih se ne čuva duže od jednog dana.** Opcija „čuvaj 30 dana“ se ne pravi (tuđi lični podaci na Mac-u, mala korist; za čuvanje postoji izvoz u CSV).
- **Slanje ugovora kupcu mejlom iz aplikacije: ne radi se** (odluka 02.12.2026: veći rizik od koristi, ugovor sadrži JMBG i adresu).
- **Novo ime aplikacije: odlučeno 06.12.2026, eIsprava** (vidi vrh ovog fajla). Istorija izbora: korisnik je želeo ime u stilu „eŠalter“. Slobodni i bez upotrebe u Srbiji (02.12.2026): **ePult** (epult.rs slobodan, epult.com zauzet), **eIsprava** (.rs i .com slobodni), **eLična** (elicna.rs, elična.rs i elicna.com slobodni), mojŠalter (.rs i .com slobodni). Otpada ePečat (državni „e-Pečat u klaudu“). Kandidat „eŠalter“ (korisniku se dopada, još razmišlja). Provereno 02.12.2026: esalter.rs i ešalter.rs su slobodni, ali „eŠalter“ je već naziv državnog servisa Republičkog geodetskog zavoda (esalter.rgz.gov.rs), a esalter.com od 09.2026. koristi hrvatski servis za poreske obrasce. Rizik od zabune sa državom i spora oko imena.
  - **Novih 20 kandidata (06.12.2026, domeni provereni whois-om; ✓ slobodan, ✗ zauzet):** eOčitaj (.rs ✓ .com ✓), Očitaj (✓ ✓), Očitano (✓ ✓), ČipČitač (✓ ✓), SveUČipu (✓ ✓), eČip (✓ ✗), Čipko (✓ ✗), Šalterko (✓ ✓), Šalter24 (✓ ✓), BrziŠalter (✓ ✓), LakiŠalter (✓ ✓), eProzorče (✓ ✓), eŠtambilj (✓ ✓), Štambilj (✓ ✗), eČinovnik (✓ ✓), eKartoteka (✓ ✓), eUpisnik (✓ ✓), eIspis (✓ ✓), Ispravko (✓ ✗), Idento (✓ ✗). Otpali zbog zauzetog .rs: eKartica, MojaKartica, eČitač, Kartomat, Čitko, Identa, eBiro. Slobodan domen ne znači slobodno ime: pre odluke proveriti žigove (Zavod za intelektualnu svojinu) i prodavnice aplikacija.

- Opis na hover: urađeno u v2.21.0. Novi ekrani dobijaju `.help(...)` za svako dugme i polje.

## Sledeće funkcije

### Evidencija članova: urađeno u v2.25.0, dorađeno u v2.26.0 (paket Poslovni)

Za teretane, klubove i biblioteke: posle očitavanja dugme „Unesi korisnika“, aplikacija prepoznaje novog i postojećeg korisnika, beleži dolaske i prikazuje tabelu sa slikama, pretragom, filterima i statistikom. JMBG se ne čuva, korisnik se prepoznaje po njegovom otisku (SHA-256).

- Nazivi promenjeni u v2.26.0: „Korisnici“ u „Evidencija članova“, „Obrasci“ u „Obrasci za firme“. Dolazak postojećeg člana se beleži sam dok je ekran otvoren; nova osoba samo klikom (pristanak).

### Usluge za firme: urađeno u v2.23.0 (ekran „Obrasci“, paket Poslovni)

Sve koriste podatke koje aplikacija već čita sa lične karte. Kasnije, po povratnim informacijama: tačan raspored polja iz stvarnih obrazaca auto škola i portala za sezonske poslove.

- **Identifikacija stranke (sprečavanje pranja novca):** obrazac sa podacima, fotografijom, datumom i vremenom identifikacije, za menjačnice, agencije za nekretnine, računovođe, advokate, zalagaonice i prodavce vozila. Zakon o sprečavanju pranja novca traži da čuvaju te podatke.
- **Otkupni list:** otkup zlata, sekundarnih sirovina i polovne robe, gde se upisuju podaci prodavca.
- **Pristupnica za člana:** teretane, sportski klubovi, udruženja, biblioteke (podaci člana, saglasnost za obradu podataka).
- **Prijava kandidata za auto školu:** podaci kandidata poređani kao u obrascu za prijavu.
- **Sezonski i povremeni poslovi:** podaci radnika za prijavu na portalu za sezonski rad i ugovor o privremenim i povremenim poslovima.
- **Komisiona prodaja vozila:** ugovor za auto placeve (vlasnik daje vozilo placu na prodaju), uz saobraćajnu.

### Može da se napravi, ali ne može da se testira bez korisnika (TODO, 02.12.2026)

- **ePorezi bez SmartBox-a: urađeno u v2.20.0, prijava potvrđena na pravom ePorezi 04.12.2026 (Brave).** Potpis prave poreske prijave još nije proveren: proverava se prvi put kada korisnik bude imao pravu prijavu za podnošenje (probni obrazac se ne potpisuje jer se potpisan podnosi). Lokalni WebSocket server (127.0.0.1:17165/20806/65097, samo poreklo eporezi.purs.gov.rs i test.purs.gov.rs), XML-DSig potpis (C14N, RSA-SHA256, enveloped) kvalifikovanim sertifikatom. Provereno: protokol bez PIN-a, potpis XML-a test ključem nezavisno potvrđen (signxml), izmena dokumenta se otkriva. Prava prijava na ePorezi sa PIN-om: samo kad je brojač 3. Safari možda blokira ws:// sa https stranice; tada Chrome ili Brave.
- **APR bez NexU-a: preskočeno (03.12.2026).** APR ima zvaničan NexU-APR za macOS (2.06, dmg na aplikacije3.apr.gov.rs/ElektronskoPotpisivanje). APR razgovara sa njim preko HTTPS-a na localhost:9889 (`/rest/apr/status`, `/rest/apr/sign`, XAdES-BASELINE-B, dokument preuzima i šalje sam NexU). Zamena bi tražila upis sopstvenog root sertifikata u Keychain i XAdES potpis, a ne može da se proveri bez pravog APR postupka.
- **CROSO:** potpis ide preko njihove aplikacije Security Tray (lokalni servis na localhost:9877, uputstvo „Problemi sa aplikacijom“ na croso.gov.rs). Na Mac-u radi samo prijava preko eID.gov.rs. Zamena kao kod SmartBox-a traži snimak saobraćaja sa Windows računara na kom Security Tray radi, uz korisnika koji ima pravu CROSO prijavu.
- **PKS kartice:** čitanje sertifikata (ATR „SCE 8.0-C1V0“ je isti kao kod jedne vrste zdravstvene knjižice, pa se razlikuju po aplikacijama na kartici). Treba PKS kartica za test.
- **Kvalifikovani vremenski žig (Pošta):** sada se koristi besplatan DigiCert/FreeTSA žig (nije kvalifikovan u Srbiji). Kvalifikovani žig Pošte se plaća; opcija za Poslovni paket.

### Preskočeno (ne može da se uradi)

- **Oružni list i dozvola za nošenje oružja:** sadržaj kartice nije javno poznat i nemamo karticu. Plan rada i istraživanje (05.12.2026): [TODO-ORUZNI-LIST.md](TODO-ORUZNI-LIST.md).
- **Izabrani lekar:** nije zapisan na zdravstvenoj knjižici; vidi se samo uz prijavu na državni zdravstveni portal.
- **Overa knjižice preko RFZO-a:** RFZO nema javni API; postojeća rešenja koriste nedokumentovani ključ sa njihove stranice.

- **Saobraćajna dozvola:** urađeno u v2.3.0 (BER format iz Baš Čelika). Proveriti na pravoj saobraćajnoj sa `--probe` čim bude dostupna.
- **Overa zdravstvene knjižice sa RFZO-a.** Datum overe se ne upisuje na karticu. Baš Čelik ga preuzima sa `rfzo.rs/api_overa.php` uz ključ sa njihove stranice. Za sada aplikacija nudi link ka proveri na rfzo.rs.
- **Potpis više dokumenata, Word/ODT/RTF/TXT/HTML u PDF pa potpis, vidljiv pečat potpisa:** urađeno u v2.15.0.
- **Ugovori iz šablona (vozilo, stvari, zakup stana, zajam, punomoćje) i prijava gosta za eTurista:** urađeno u v2.15.0. Sopstveni Word šabloni firme (oznake `{{ime}}`, `{{jmbg}}`…): urađeno u v2.27.0, jedna osoba po dokumentu; više kartica u jednom šablonu kasnije, po potrebi. Firma kao ugovorna strana: urađeno u v2.21.0.
- **Elektronsko potpisivanje PDF-a:** urađeno u v2.12.0 (PAdES, potpis preko APDU komandi aplikacije, bez keychain-a). Proveriti na pravoj kartici: nova kartica (SCE 8.0) ima jedan sertifikat; da li ima nonRepudiation vidi se u `--probe`.
- **Provera potpisanog PDF-a:** urađeno u v2.11.0. Dodati korene Halcom, E-Smart i PKS kada se nađu na zvaničnim sajtovima sa objavljenim otiscima.
- **ePorezi.** Portal traži aplikaciju Smartbox. Baš Čelik ume da je emulira (`internal/smartbox`).
- **Čitanje sertifikata:** urađeno u v2.10.0 (rok važenja i brojač PIN-a na ekranu lične karte, podsetnik pre isteka).

## Istraživanje tržišta (04.12.2026)

Izvori: prijave korisnika za Baš Čelik i srb-id-pkcs11 na GitHub-u, App Store (ConsentID 1,7/5), Adobe forum, uputstva eUprave i Poreske uprave.

- Najčešće žalbe: instalacija na Mac-u za ljude koji nisu programeri (nepotpisan program, kompajliranje), kartice koje se ne čitaju (nove lične karte, stranci, knjižice, nove saobraćajne), različit MUP softver za kartice pre i posle 18.08.2014, ePorezi na Mac-u (do decembra 2024. samo Windows; SmartBox sada postoji i za macOS), PIN za ePoreze prolazi kroz stranicu, ConsentID nepraktičan za firme, Acrobat na Mac-u ne vidi sertifikat.
- Urađeno posle istraživanja (v2.24.0): „Upiši u formu“ (⌃⌥V, Poslovni), unos PIN-a za ePoreze u prozoru aplikacije kada je polje na stranici prazno, prednosti u README-u.
- Otvoreno:
  - **CROSO potpisivanje:** Security Tray (localhost:9877). Može samo uz korisnika koji ima CROSO postupak i Windows računar (snimiti protokol pa ga zameniti, kao SmartBox).
  - **Provera na pravim karticama:** lična karta za strance, nova saobraćajna, starije knjižice (`--probe`).
  - **Lokalni API za web sisteme firmi** (hotelski programi, rent-a-car): HTTP na 127.0.0.1 sa listom dozvoljenih sajtova. Tek kada neka firma zatraži integraciju; do tada „Upiši u formu“ pokriva potrebu.
  - **Sertifikati sa saobraćajne i knjižice:** potvrda da podaci nisu menjani (potpis izdavaoca). Treba prava saobraćajna za test.
  - **macOS 13 (Ventura): urađeno u v2.25.0** (Compat.swift). Nije provereno na Mac-u sa Ventura sistemom.
  - **Windows verzija:** većina žalbi na državni softver dolazi sa Windows-a. Strateška odluka, nije planirano.

## Druge upotrebe čitača i kartice

- Prijava na državne portale preko eID.gov.rs: eUprava, eFaktura (SEF), APR, CROSO, eZUP i drugi portali koji koriste prijavu kvalifikovanim sertifikatom.
- Potvrda identiteta pri elektronskoj zameni vozačke dozvole na eUpravi.
- Firme koje uzimaju podatke sa lične karte: rent-a-car, hoteli i smeštaj (prijava gostiju), auto škole, agencije za registraciju vozila, osiguranja, notari, banke. Lista očitanih i CSV izvoz su napravljeni za njih.
- Apoteke, ordinacije i laboratorije: čitanje zdravstvene knjižice umesto prepisivanja LBO broja.
- Isti čitač radi i sa karticama drugih izdavalaca sertifikata (Pošta, PKS, Halcom, E-Smart). Za njih je potreban softver tog izdavaoca. Podrška za njih je moguća kasnije, posle provere njihovih modula za macOS.
