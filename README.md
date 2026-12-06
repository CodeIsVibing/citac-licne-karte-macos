# eIsprava za Mac

Do verzije 2.31 aplikacija se zvala „Čitač lične karte“. Ažuriranje na novo ime je automatsko i čuva sve podatke.

Aplikacija za macOS koja čita srpsku ličnu kartu, zdravstvenu knjižicu i saobraćajnu dozvolu sa čipom, prikazuje podatke i fotografiju, štampa ih i čuva kao PDF. Usput podešava Firefox za prijavu ličnom kartom na eUpravu i eFakturu (SEF).

Podaci ostaju na vašem Mac-u. Aplikacija ih nigde ne šalje.

## Zašto ova aplikacija

- **Instalacija jednom komandom.** Nema kompajliranja, nema poruke „aplikacija je oštećena“ i nema dodatnih programa.
- **Jedan program za sve kartice.** Stare i nove lične karte, lične karte za strance, zdravstvene knjižice i saobraćajne dozvole. Ne birate drajver prema datumu izdavanja kartice.
- **Prijava ličnom kartom u svakom pregledaču**, bez aplikacije ConsentID na telefonu. Pogodno za firme u kojima više ljudi radi na istom računaru.
- **ePorezi bez programa SmartBox.** PIN može da se unese u prozoru aplikacije, pa ne prolazi kroz web stranicu.
- **Elektronski potpis PDF-a bez Adobe Acrobat-a**, u formatu koji Acrobat prepoznaje.

## Instalacija

1. Priključite čitač kartica na Mac.
2. Otvorite **Terminal** (Cmd + razmak, ukucajte „Terminal“, Enter) i nalepite:

```bash
curl -fsSL https://raw.githubusercontent.com/CodeIsVibing/citac-licne-karte-macos/main/install.sh | bash
```

3. Unesite lozinku Mac-a kada je Terminal zatraži. Dok kucate, slova se ne vide. To je normalno.
4. Aplikacija **eIsprava** se sama otvara. Posle je nalazite u folderu Applications i u Launchpad-u.

Potreban je macOS 13 (Ventura) ili noviji, na Apple Silicon ili Intel Mac-u (Mac-ovi od 2017. godine).

## Šta aplikacija radi

- **Otvara se sama kada ubacite karticu** (može da se isključi u Podešavanjima, Cmd + zarez).
- **Čita karticu čim je ubacite.** Na ekranu se vidi svaki korak: prepoznavanje kartice, podaci o dokumentu, lični podaci, adresa, fotografija.
- **Lična karta:** sve vrste od 2008. do danas, uključujući ličnu kartu za strance i dozvolu za boravak.
- **Zdravstvena knjižica (RFZO):** podaci o osiguraniku, adresa, osnov osiguranja i nosilac osiguranja.
- **Saobraćajna dozvola:** registarska oznaka, vlasnik, korisnik i podaci o vozilu.
- **Štampa i PDF** u rasporedu kao zvanični izveštaj, sa nazivima polja na ćirilici ili latinici. Opcija „Štampaj odmah po čitanju kartice“ štampa svaku ubačenu karticu bez klika.
- **Ćirilica ili latinica** za celu aplikaciju, podatke sa kartice i štampu, jednim izborom u Podešavanjima. Ćirilica je podrazumevana; imena programa, ekstenzije, tablice i marka vozila ostaju kao u originalu.
- **Kopiranje jednim klikom:** klik na JMBG, adresu ili bilo koji podatak ga kopira.
- **Rezervna kopija evidencije** (Podešavanja > Podaci): članovi sa slikama, vozila, dolasci, članarine i brojač radnih naloga u jednom fajlu sa lozinkom. Isti fajl prenosi evidenciju na drugi računar.
- **Dnevnik obrade podataka i izjava o obradi** (Podešavanja > Podaci): ko je kada očitan, štampan ili sačuvan, bez JMBG-a, sa izvozom u Excel. Izjava je gotov tekst za politiku privatnosti ili inspekciju.
- **Lista očitanih dokumenata** sa izvozom u Excel (CSV). Klik na „Očitano“ otvara veći pregled sa pretragom.
- **Upozorenje za istek:** narandžasto kada dokument ističe za manje od 60 dana, crveno kada je istekao. Saobraćajna dozvola bez roka važenja (nove kartice) piše se zeleno „bez roka važenja“; stara sa datumom se ne prikazuje kao istekla, jer ne mora da se menja.
- **Saobraćajna dozvola:** svi podaci o vozilu i vlasniku, dugmad za ugovor o kupoprodaji vozila i komisionu prodaju sa već upisanim vozilom, kopiranje broja šasije i vodič „Promena vlasnika: korak po korak“ (overa, porez, osiguranje, MUP).
- **Podsetnik za registraciju:** datum isteka registracije nije na čipu, pa ga upišete jednom sa nalepnice. macOS vas podseća 30 i 7 dana pre isteka i na dan isteka, i kada je aplikacija zatvorena.
- **Evidencija vozila:** za auto servise, vulkanizere, perionice i tehničke preglede. Vozilo se upisuje sa saobraćajne jednim klikom, a za svaki dolazak se beleže kilometraža i šta je urađeno. Telefon vlasnika, napomena, sledeći servis, rok registracije, pretraga po tablicama, filteri i izvoz u Excel. JMBG vlasnika se ne čuva. „Upiši u formu“ i sopstveni Word šabloni rade i sa podacima vozila.
- **Radni nalog** za servis, sa vozilom sa saobraćajne ili iz evidencije, kvarom, radovima, delovima i cenom. Broj naloga raste sam.
- **Treba pozvati:** vlasnici kojima uskoro ističe servis ili registracija, sa pozivom i porukom preko telefona povezanog sa Mac-om.
- **Provera zaloge:** broj šasije se kopira, a otvara se pretraga registra založnog prava (APR).
- **Prijava na eUpravu i eFakturu** u Safari-ju, Chrome-u, Brave-u i Firefox-u.
- **Promena PIN-a** lične karte, uz prikaz broja preostalih pokušaja.
- **Sertifikat i PIN:** na ekranu lične karte piše do kada važi sertifikat za eUpravu i koliko je PIN pokušaja preostalo. Mesec dana pre isteka stiže upozorenje, a dugme „Podseti me pre isteka“ zakazuje obaveštenja u macOS-u.
- **Potpiši dokument:** potpis jednog ili više dokumenata sertifikatom sa lične karte, jednim PIN-om, u PAdES formatu koji prepoznaje Adobe. Prima PDF, Word (.docx, .doc), OpenDocument (.odt), RTF, TXT, Markdown i HTML; tekstualni dokumenti se pretvaraju u PDF. Pečat potpisa na poslednjoj strani po izboru. Originali ostaju nepromenjeni, potpisane kopije se čuvaju pored njih. Aplikacija nikad ne troši poslednji PIN pokušaj.
- **Ugovori:** kupoprodaja vozila, kupoprodaja stvari, zakup stana, zajam novca, punomoćje, priznanica, kapara, poklon, ovlašćenje za upravljanje vozilom, zapisnik o primopredaji stana, ugovor o delu, zakup poslovnog prostora, najam vozila, zapisnik o primopredaji vozila (kilometraža, gorivo, ključevi, oprema, oštećenja) i saglasnost za putovanje deteta. Podaci strana i vozila se upisuju sa kartica, iznos se ispisuje i slovima. Poslednje korišćeni šablon je prvi.
- **ePorezi bez programa SmartBox:** prijava i potpis poreskih prijava ličnom kartom dok je aplikacija otvorena. Ako polje za PIN na stranici ostavite prazno, aplikacija traži PIN u svom prozoru.
- **Vremenski žig:** potpisi dobijaju žig nezavisne službe (RFC 3161), pa vreme potpisa ne zavisi od sata na računaru.
- **Upiši u formu (⌃⌥V):** u bilo kom programu ili na sajtu kliknite u prvo polje formulara i pritisnite ⌃⌥V. Aplikacija ukuca podatke sa kartice, polje po polje, redom koji sami podesite. Lična karta i saobraćajna dozvola imaju svaka svoj spisak polja (za saobraćajnu: registarska oznaka, marka, model, broj šasije, vlasnik…). Traži dozvolu za Pristupačnost u Podešavanjima sistema, jednom.
- **Evidencija članova:** za teretane, klubove i biblioteke. Novu osobu upisujete jednim klikom, a dolazak člana se beleži sam čim se kartica očita. Članarina sa datumom važenja i upozorenjem kad istekne, tabela svih članova sa fotografijama, pretragom, filterima i statistikom, izvoz u Excel. JMBG se ne čuva.
- **Obrasci za firme:** identifikacija stranke (sprečavanje pranja novca), otkupni list, pristupnica, prijava kandidata za auto školu, prijava sezonskog radnika, ugovor o privremenim i povremenim poslovima, komisiona prodaja vozila i rent-a-car ugovor (korisnik sa lične karte, vozilo sa saobraćajne, broj vozačke, period, cena, depozit, kilometraža, gorivo, oštećenja). I sopstveni Word šabloni firme, za obrasce i za ugovore: oznake kao {{ime}}, {{jmbg}} ili {{registarska_oznaka}} u vašem dokumentu aplikacija popuni podacima sa poslednje očitane lične karte i saobraćajne. „Preuzmi primer…“ daje gotov .docx za izmenu.
- **Uklanjanje:** Podešavanja > Opšte > „Ukloni aplikaciju sa ovog Mac-a“ briše aplikaciju i sve što je instalirala.
- **Prijava gosta (eTurista):** podaci sa lične karte gosta redom kojim ih traži forma, kopiranje jednim klikom i plutajući prozor iznad pregledača.
- **Proveri potpis:** ko je potpisao PDF, kada, i da li je dokument menjan posle potpisa (poređenje strana sa potpisanom verzijom, overa dokumenta). Prepoznaje MUP (lična karta), potpis u oblaku (eID) i Poštu.
- **Predlog ili poruka:** forma za predloge i izveštaj kada čitač ili kartica nisu prepoznati, šalje se direktno iz aplikacije (Cloudflare Worker u folderu `worker/`). Za nepoznatu karticu ili čitač izveštaj se šalje i automatski, bez ličnih podataka (isključuje se u Podešavanjima).
- **Vodič „Šta mi treba?“** za elektronski potpis: potpis telefonom, promena telefona, greške u aplikaciji ConsentID, istekao sertifikat, zaključan PIN.
- **Licenca:** 30 dana sve funkcije besplatno. Posle toga čitanje, prikaz, štampa, PDF i kopiranje ostaju besplatni, a ostalo otključava ključ za paket Lični ili Poslovni (ekran „Licenca“ dole u bočnoj traci).
- **Podešavanja (Cmd + zarez):** pismo, štampa odmah po čitanju, lista očitanih, ePorezi i automatski izveštaji.
- **Ažuriranje:** dugme „Proveri ažuriranja“ u bočnoj traci i u meniju. Kada izađe nova verzija, aplikacija je instalira jednim klikom sa GitHub-a.

## Prijava na eUpravu i eFakturu

MUP ne izdaje softver za lične karte za macOS. Aplikacija zato donosi dva puta do prijave:

- **Safari, Chrome i Brave** (od verzije 2.1.0): aplikacija instalira sistemski drajver za srpsku ličnu kartu. Kada portal zatraži sertifikat, izaberite sertifikat sa lične karte. macOS onda prikazuje svoj prozor za PIN.
- **Firefox**: instalacija dodaje modul srb-id-pkcs11 u Firefox.

Zaštita PIN-a: drajver ne šalje PIN kartici kada joj je ostao jedan pokušaj ili nijedan. Ako vas Safari odbije posle pogrešnog PIN-a, prijavite se jednom u Firefox-u sa tačnim PIN-om. Tačan PIN vraća brojač na 3.

Posle instalacije izvadite ličnu kartu i ubacite je ponovo, da je macOS prepozna preko novog drajvera. U aplikaciji, u delu **Prijava na eUpravu**, vidite stanje oba puta i dugmad koja otvaraju portale.

## Zašto Terminal

Aplikacija se distribuira preko GitHub-a, bez Apple Developer naloga. Komanda u Terminalu proverava SHA-256 otisak preuzete aplikacije, instalira je i podešava Firefox. Ako se otisak ne poklapa, ništa se ne instalira.

## Uklanjanje

```bash
launchctl bootout gui/$(id -u)/rs.eisprava.card-watcher
rm -f ~/Library/LaunchAgents/rs.eisprava.card-watcher.plist
pluginkit -r "/Applications/eIsprava.app/Contents/PlugIns/CitacToken.appex"
sudo rm -rf "/Applications/eIsprava.app"
sudo defaults delete /Library/Preferences/org.mozilla.firefox SecurityDevices
sudo rm -r "/Library/Application Support/srb-id-pkcs11"
```

## Bezbednost i licence

- Protokol za čitanje kartica preuzet je iz projekta [Baš Čelik](https://github.com/ubavic/bas-celik) (© Nikola Ubavić, MIT licenca) i prepisan u Swift.
- Sistemski drajver za Safari, Chrome i Brave koristi raspored kartice i komande iz srb-id-pkcs11. Kartica potpisuje, a PIN se šalje direktno kartici preko macOS prozora za PIN.
- Modul za prijavu u Firefox-u je [srb-id-pkcs11](https://github.com/ubavic/srb-id-pkcs11) (Nikola Ubavić, javno dobro). Aplikacija nosi tačno određenu verziju (v0.6.0), proverenu po SHA-256 otisku.
- Ovo nije zvanični softver MUP-a ni RFZO-a. Izveštaj koji aplikacija štampa nije zvanična isprava.

Pun tekst licenci je u [LICENSE-THIRD-PARTY.txt](LICENSE-THIRD-PARTY.txt).

## Testirano

macOS 26, Apple Silicon:

| Čitač | Kartica |
|---|---|
| Hama | lična karta, ATR "SCE 8.0-C2V0" |
| Realtek "Generic Smart Card Reader Interface" (USB `0bda:0165`) | lična karta Gemalto, izdavana od 2014. |

Čitači ne traže poseban drajver. macOS ih prepoznaje preko ugrađenog CCID drajvera.

## Za programere

```bash
swift build && .build/debug/CitacLicneKarte --self-test   # provera čitanja na virtuelnoj kartici
.build/debug/CitacLicneKarte --demo                       # izmišljeni podaci, za snimke ekrana
./build.sh 2.4.0                                          # universal .app i zip za GitHub release
./deploy-local.sh                                         # instalira dist/ build u /Applications i ponovo ga otvara
```

Posle `build.sh` upišite novi SHA-256 i verziju u `install.sh`, pa napravite GitHub release sa zip fajlom.
