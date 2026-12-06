# TODO: oružni list i dozvola za nošenje oružja

Istraživanje: 05.12.2026. Pravni osnov je novi Zakon o oružju i municiji („Sl. glasnik RS“ 63/2026). Usvojen je 10.07.2026, a primenjuje se od **18.04.2027**. Brojevi članova u ovom spisku odnose se na taj zakon (tekst usvojenog zakona sa sajta Narodne skupštine, 2044-26).

## Šta ljudi traže, šta im fali, šta ih nervira

**Vlasnici oružja**
- Procedura je složena, nejasna i skupa: lekarski pregled, takse, obrazac, više odlazaka u policiju.
- Rokove pamte sami, a kazna za propušten rok ide do 150.000 dinara, uz oduzimanje oružja.
- Novi zakon donosi nova pravila: 100 metaka za oružje za ličnu bezbednost, kasa za pet i više komada, stroža posluga, nasleđe za godinu dana. Malo ko ih zna napamet.
- Odobrenje za nabavku čeka se i do dva meseca, a važi samo šest meseci. Posle toga sve kreće iz početka.
- MUP aplikacija za čitanje oružnog lista (CEDO) je za Windows. Za Mac nema ništa (nije provereno da li postoji novija verzija).

**Prodavnice oružja i municije**
- Evidenciju vode u pisanom i elektronskom obliku, trajno (čl. 97).
- Za svaku prodaju prepisuju ručno: kategoriju, marku, model, kalibar, fabrički broj, broj isprave, izdavaoca, datum, ime, JMBG, broj lične karte, prebivalište (čl. 94).
- Svaku prodaju prijavljuju MUP-u u roku od 15 dana (čl. 63).
- Izvod iz evidencija za prethodnu godinu šalju do 31. januara, elektronski (čl. 97).
- Pre prodaje proveravaju oružni list u MUP aplikaciji (čl. 63, 64).
- Municiju prodaju samo za kalibar koji kupac ima registrovan (čl. 36). Za oružje za ličnu bezbednost prodaju samo uz odobrenje, najviše 100 komada godišnje.

**Civilna strelišta**
- Za svakog korisnika vode evidenciju: ime, prezime, JMBG, broj lične karte ili pasoša, vreme, kalibar i količinu municije, korišćeno oružje (čl. 96).
- Korisnik mora imati 18 godina i važeću ličnu kartu ili pasoš (čl. 67).
- Instruktor mora da upozna korisnika sa bezbednim rukovanjem, osim ako korisnik ima oružni list ili je sportski strelac (čl. 67).
- Svako takmičenje prijavljuju MUP-u najkasnije 72 sata ranije (čl. 71).

**Serviseri oružja**
- Vode evidenciju popravljenog i prepravljenog oružja sa podacima iz isprava o oružju (čl. 95).
- Svaku prepravku prijavljuju MUP-u u roku od 15 dana, sa oznakama zamenjenih delova (čl. 60).
- Zamenjeni označeni deo vraćaju vlasniku, a vlasnik ga predaje MUP-u u roku od osam dana (čl. 60).

**Lovačka i streljačka udruženja, klubovi**
- Posluga oružja članovima ima uslove i rokove (čl. 45), a evidenciju posluge vode firme (čl. 92).
- Sportski strelci dokazuju aktivnost na svake dve godine, do 31. januara (čl. 49).

## TODO

### 0. Preduslov (bez ovoga ništa dalje)
- [ ] Nabaviti pravi oružni list i dozvolu za nošenje i snimiti ih (v2.32.0, komanda `--dump --full`, uz pristanak vlasnika):
  1. Kopija aplikacije sa debug binarnim i entitlement-om (kao za `--probe`), pa `eIsprava --dump --full` kroz `script -q /dev/null`. Traje 20 do 60 minuta; šalje samo SELECT, READ BINARY, READ RECORD, GET RESPONSE i GET DATA, nikad PIN.
  2. Snimak je šifrovan u `~/Documents/eIsprava snimci kartica/` (ključ u `~/Documents/kredencijali/eIsprava-snimci-kartica-kljuc`). Proveriti: `--dump-replay <fajl>`.
  3. Fotografisati odštampana polja kartice i, ako je dostupan, ekran MUP CEDO aplikacije za isti oružni list.
  4. Kada se format odredi: anonimni fixture za testove (`--dump-anon in out.json`), pa original obrisati.
- [ ] Odrediti format podataka (BER kao saobraćajna ili nešto drugo) i da li čitanje traži PIN.
- [ ] Ako je MUP CEDO dostupan, uporediti njegov prikaz sa onim što pročitamo.
- [ ] Prepoznati vrstu isprave: oružni list za ličnu bezbednost, za držanje i nošenje, za pravna lica, kolekcionarski, dozvola za nošenje (čl. 24, 46).

### 1. Prikaz kartice (kao za ličnu kartu i saobraćajnu)
- [ ] Ekran oružnog lista: vlasnik, vrsta isprave, za svako oružje kategorija, marka, model, kalibar i fabrički broj, izdavalac, datumi.
- [ ] Više komada oružja na jednom listu prikazati kao listu.
- [ ] Kopiranje fabričkog broja jednim klikom.
- [ ] Dozvola za nošenje: rok važenja pet godina (čl. 46), zelena, žuta ili crvena oznaka kao kod lične karte.
- [ ] Isprave izdate po starom zakonu važe do datuma na njima (čl. 112). Nove nemaju rok. Prikazati to tačno, bez lažnog „isteklo“.
- [ ] „Upiši u formu“ (⌃⌥V) i Word šabloni: posebna lista polja za oružni list.
- [ ] Self-test sa izmišljenim podacima i demo kartica za snimke ekrana.

### 2. Podsetnici za vlasnika
- [ ] Lekarsko uverenje: važi do pet godina, novo se predaje najkasnije 15 dana pre isteka (čl. 14, 49). Datum se upisuje jednom, podsetnik 60, 30 i 15 dana ranije.
- [ ] Dozvola za nošenje: podsetnik pre isteka.
- [ ] Sportsko oružje: dokaz o takmičenju ili članstvu svake druge godine do 31. januara (čl. 49).
- [ ] Prelazni rok: višak municije preko 100 komada predati ili prodati u roku od tri meseca od 18.04.2027 (čl. 120). Jednokratna napomena za oružje za ličnu bezbednost.
- [ ] Odobrenje za nabavku municije važi 12 meseci (čl. 36): podsetnik pre isteka.

### 3. Vodiči korak po korak (kao „Promena vlasnika“ za vozila)
- [ ] Prodaja oružja drugom licu: ugovor u pisanom obliku sa overom kod javnog beležnika, kupac mora da ima odobrenje za nabavku, registracija u roku od osam dana (čl. 33).
- [ ] Promena adrese: oružni list se nosi u policiju u roku od 15 dana (čl. 23).
- [ ] Nestanak oružja ili oružnog lista: prijava najkasnije za 24 sata (čl. 55).
- [ ] Nasleđe: policija preuzima oružje, naslednik ima godinu dana od pravnosnažnog rešenja o nasleđivanju (čl. 53).
- [ ] Čuvanje: municija odvojeno od oružja, zaključana; za pet i više komada vatrenog oružja metalna kasa ili orman (čl. 37, 43).
- [ ] Posluga: kome i pod kojim uslovima sme da se pozajmi oružje (čl. 45).

### 4. Obrasci i ugovori
- [ ] Ugovor o kupoprodaji oružja (prodavac sa oružnog lista, kupac sa lične karte, oružje sa kartice), sa napomenom o overi kod javnog beležnika i broju odobrenja kupca.
- [ ] Izjava o upoznavanju sa bezbednim rukovanjem za strelište, za potpis korisnika.
- [ ] Prijemnica i radni nalog za servis oružja (proširiti postojeći radni nalog).
- [ ] Komisiona prodaja oružja: ugovor i evidencija (čl. 94 stav 2).

### 5. Evidencija za prodavnice oružja (najveća korist)
- [ ] Knjiga nabavljenog i prodatog oružja i municije sa svim poljima iz čl. 94. Kupac se upisuje sa lične karte, oružje i isprava sa oružnog lista.
- [ ] Provera kalibra: upozorenje ako municija nije za kalibar upisan na oružnom listu (čl. 36).
- [ ] Oružje za ličnu bezbednost: broj odobrenja za municiju, najviše 100 komada (čl. 36, 64).
- [ ] Polje „Provereno u MUP aplikaciji“ pre svake prodaje (čl. 63, 64). Direktnu vezu sa MUP aplikacijom nije moguće napraviti, jer nema javnog pristupa.
- [ ] Spisak prodaja koje još nisu prijavljene MUP-u, sa brojem preostalih dana od 15 (čl. 63).
- [ ] Godišnji izvod za MUP do 31. januara, izvoz u Excel i PDF, sa podsetnikom u januaru (čl. 97).
- [ ] Evidencija komisione prodaje i opreme za punjenje municije (čl. 94).
- [ ] Trajno čuvanje: rezervna kopija i izvoz cele evidencije (čl. 97).

### 6. Evidencija za civilna strelišta
- [ ] Knjiga korisnika iz čl. 96: lična karta ili pasoš daje ime, JMBG i broj isprave, oružni list daje oružje.
- [ ] Provera 18 godina i važenja lične karte pri upisu (čl. 67).
- [ ] Oznaka „ima oružni list, bez obaveznog upoznavanja“ kad je oružni list očitan (čl. 67).
- [ ] Kalibar i broj potrošenih metaka po dolasku, zbir po danu.
- [ ] Podsetnik da se takmičenje prijavi MUP-u 72 sata ranije, sa gotovim tekstom prijave (čl. 71).
- [ ] Izvoz za godišnji izvod (čl. 97).

### 7. Evidencija za servisere oružja
- [ ] Knjiga popravljenog i prepravljenog oružja sa podacima sa oružnog lista (čl. 95).
- [ ] Rok od 15 dana za prijavu prepravke MUP-u, sa spiskom neprijavljenih (čl. 60).
- [ ] Potvrda vlasniku o vraćenom zamenjenom delu i podsetnik da ga preda MUP-u za osam dana (čl. 60).

### 8. Klubovi i udruženja
- [ ] Evidencija posluge oružja (čl. 92), sa trajanjem do šest meseci godišnje kad vlasnik nije prisutan (čl. 45).
- [ ] Spisak članova i njihovog oružja, sa podsetnikom za dvogodišnji dokaz sportskih strelaca (čl. 49).

### 9. Zaštita podataka
- [ ] Za ove evidencije zakon traži JMBG (čl. 92 do 96). JMBG se upisuje samo u njih, nigde drugde, kao i do sada.
- [ ] Evidencije šifrovane na disku i zaključane lozinkom ili Touch ID-jem.
- [ ] Napomena u aplikaciji: evidencija se čuva samo na ovom Mac-u, a za rezervnu kopiju je odgovoran korisnik.

### Kasnije, kad MUP objavi
- [ ] Jedinstvena evidencija MUP-a (čl. 97 stav 8): kad bude postojala, firme unose podatke tamo i više ne vode papirnu knjigu. Pratiti da li će imati uvoz iz fajla.
- [ ] Novi pravilnici o obrascima i evidencijama (čl. 122): uskladiti polja kad budu objavljeni.

## Ko ima najviše koristi
1. Prodavnice oružja i municije (tačke 5, 4).
2. Civilna strelišta i streljački klubovi (tačke 6, 8).
3. Serviseri oružja (tačka 7).
4. Vlasnici oružja i lovci (tačke 1, 2, 3).
5. Advokati i javni beležnici kod prodaje oružja (tačka 4).

## Izvori
- Zakon o oružju i municiji, usvojeni tekst: https://www.parlament.gov.rs/upload/archive/files/lat/pdf/zakoni/14_saziv/2044-26-lat..pdf
- Paragraf, usvajanje zakona: https://www.paragraf.rs/dnevne-vesti/140726/140726-vest3.html
- Glas javnosti, početak primene: http://www.glas-javnosti.rs/vesti/drustvo/novi-zakon-o-oruzju-stupio-na-snagu-kada-pocinje-primena-i-koja-su-ogranicenja-uvedena
- Overa, pregled izmena: https://www.overa.rs/novi-zakon-o-oruzju-i-municiji/
- Nova ekonomija, frustracije pri zameni: https://novaekonomija.rs/vesti-iz-zemlje/zamena-oruznih-listova-slozen-nejasan-i-skup-proces
- Lorist forum, čekanje odobrenja: https://www.lorist.co.rs/forum/index.php?topic=7758.0
- MUP, oružje i aplikacija CEDO: https://www.mup.rs/wps/portal/sr/gradjani/dokumenta/
