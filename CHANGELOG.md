# Changelog

## v2.32.2 (2026-12-06)

- **GitHub projekat se zove eisprava-macos.** Komanda za instalaciju je sada `curl -fsSL https://raw.githubusercontent.com/CodeIsVibing/eisprava-macos/main/install.sh | bash`. Starija adresa i dalje radi, pa se ranije instalirane verzije ažuriraju bez ikakve promene.

## v2.32.1 (2026-12-06)

- **Link ka stranici sa paketima** (dugme „Šta sadrži paket“ u aplikaciji i u emailu sa ključevima) vodi na queenofcompass.com/eisprava/, u skladu sa novim imenom. Ranije je vodio na adresu po imenu koje je bilo samo kandidat.

## v2.32.0 (2026-12-06)

- **Novo ime: eIsprava.** Aplikacija se do sada zvala „Čitač lične karte“. Ažuriranje je automatsko: stara aplikacija se uklanja iz foldera Applications, nova se otvara sama, a evidencija članova i vozila, podešavanja, licenca, dozvola za „Upiši u formu“ i prijava u Safari-ju ostaju. Ikonicu stare aplikacije u Dock-u zamenite novom.
- **Rezervna kopija evidencije** (Podešavanja > Podaci): članovi sa slikama, vozila, dolasci, članarine, brojač radnih naloga, zapamćena polja obrazaca i podsetnici za registraciju, u jednom fajlu zaštićenom lozinkom. Isti fajl prenosi evidenciju na drugi računar. Pri vraćanju kopije sadašnji podaci idu u Kantu.
- **Dnevnik obrade podataka** (Podešavanja > Podaci): beleži očitavanje, štampu, čuvanje fajlova i promene u evidenciji, sa vremenom, vrstom dokumenta, imenom i početnim slovom prezimena. JMBG se ne beleži. Izvoz u Excel; zapisi stariji od 12 meseci se brišu sami.
- **Izjava o obradi podataka:** gotov tekst za politiku privatnosti, oglasnu tablu ili inspekciju, sa dugmetom za kopiranje.
- **Proba u boji:** „Proba: još N dana“ je zelena od 30 do 16 dana, narandžasta od 15 do 6 i crvena od 5 do 0.
- **Licenca po računaru:** cene, ekran licence, email sa ključevima i stranica „Moja licenca“ govore o računaru umesto o Mac-u, jer ista licenca važi i za buduće verzije za druge sisteme.
- **Snimak kartice za razvoj** (`--dump`, `--dump --full`, `--dump-replay`, `--dump-anon`): čuva sve što kartica daje bez PIN-a, šifrovano, da bi se kartica koja je dostupna samo par sati (oružni list) kasnije koristila kao virtuelna. Komande za PIN, potpis i upis kartici se nikad ne šalju.

## v2.31.1 (2026-12-06)

- **Podešavanja:** svaki deo („Opšte“, „Čitanje i štampa“, „Portali“) ponovo ima svoju ikonicu i naziv. U v2.31.0 sva tri su izgledala kao „Opšte“. Promena pisma dok su Podešavanja otvorena menja tekst odmah, a ikonice ostaju.
- **Bočna traka:** u svakom delu stavke su poređane od najkraćeg naziva ka najdužem, na primer „Promena PIN-a“, „Potpis u oblaku“, „Prijava na portale“.

## v2.31.0 (2026-12-05)

- **Ćirilica je podrazumevano pismo.** Izbor pisma je samo u Podešavanjima (Cmd + zarez), a „Ћирилица“ i „Latinica“ su uvek napisani svojim pismom. Preklopnik pisma je uklonjen sa ekrana kartice i iz menija.
- **Ikonice u Podešavanjima se više ne gube** kada se pismo promeni dok su Podešavanja otvorena.
- **„Kvalifikovani sertifikat i u drugim programima“ je uključen podrazumevano**, pa Acrobat i LibreOffice odmah vide sertifikat za kvalifikovani potpis.
- **Veći pregled očitanih:** klik na „Očitano“ u bočnoj traci otvara tabelu svih kartica očitanih danas, sa pretragom, otvaranjem dvoklikom, uklanjanjem, izvozom u Excel i pražnjenjem liste.
- **Ćirilica ne prevodi imena:** nazivi programa (LibreOffice, iPhone, GitHub), ekstenzije fajlova (.pdf, .docx), valute (EUR, RSD), tablice, broj šasije, marka i model vozila ostaju napisani kao u originalu.
- **Primer Word šablona za preuzimanje:** dugme „Preuzmi primer…“ čuva jednostavan .docx (izjava za obrasce, ugovor o pružanju usluga za ugovore), dodaje ga na spisak i otvara za izmenu. Sopstveni Word šabloni sada postoje i na ekranu „Ugovori“, sa posebnim spiskom.
- **„Obrasci“ su u delu „Za firme“** u bočnoj traci, jer su deo paketa Poslovni.

## v2.30.0 (2026-12-05)

- **Radni nalog** (Obrasci za firme), za auto servise i vulkanizere: vozilo sa saobraćajne ili iz evidencije vozila, klijent (vlasnik sa saobraćajne se upisuje sam), telefon, kilometraža, prijavljeni kvar, izvršeni radovi, ugrađeni delovi, cena rada i delova sa zbirom. Broj naloga raste sam od poslednjeg odštampanog. Prazna polja ostaju kao linije za upis rukom. Potpisuju klijent i serviser.
- **Treba pozvati:** u evidenciji vozila spisak vlasnika kojima je servis za najviše 14 dana (ili je prošao) i kojima registracija ističe za najviše 30 dana. Dugme „Pozovi“ i „Poruka“ sa gotovim tekstom podsetnika idu preko telefona povezanog sa Mac-om; „Pozvan“ sklanja vozilo sa spiska na 7 dana.
- **Provera zaloge (APR):** dugme na ekranu saobraćajne i u evidenciji vozila kopira broj šasije i otvara pretragu registra založnog prava. Vodič „Promena vlasnika“ ima nov prvi korak: provera zaloge pre kupovine.
- **Brz izbor posla:** pri upisu dolaska klik na „Mali servis“, „Veliki servis“, „Gume“, „Kočnice“, „Pranje“ ili „Tehnički pregled“. Posle tehničkog pregleda registracija se produžava za godinu od starog datuma isteka, a podsetnik se pomera.
- **Ekran saobraćajne je pregledniji:** alati su podeljeni u tri dela: Registracija, Prodaja vozila, Servis i perionica.
- **Evidencija vozila:** rok registracije se upisuje i menja i iz podataka vozila, poziv vlasniku jednim klikom pored telefona, tabela bez horizontalnog klizača.

## v2.29.0 (2026-12-05)

- **Podsetnik za registraciju vozila** (paket Lični): na ekranu saobraćajne upišete jednom do kada važi registracija, sa nalepnice ili potvrde o registraciji. macOS vas podseća 30 i 7 dana pre isteka i na dan isteka, i kada je aplikacija zatvorena.
- **Evidencija vozila** (paket Poslovni), za auto servise, vulkanizere, perionice i tehničke preglede: vozilo se upisuje sa saobraćajne jednim klikom, a svaki dolazak sa kilometražom i opisom posla. Telefon vlasnika, napomena, zakazan sledeći servis, rok registracije, brojači (servis uskoro, servis prošao, registracija ističe), pretraga po tablicama bez obzira na razmake, filteri i izvoz vozila i dolazaka u Excel. JMBG vlasnika se ne čuva.
- **Rent-a-car ugovor** (Obrasci za firme): firma kao davalac, korisnik sa lične karte, vozilo sa saobraćajne, broj i rok vozačke dozvole (vozačka nema čip koji se čita), period, cena, depozit, kilometraža, gorivo, dozvoljena kilometraža, vožnja u inostranstvu i oštećenja pri preuzimanju.
- **Zapisnik o primopredaji vozila** (Ugovori): kilometraža, gorivo, ključevi, oprema i oštećenja, uz najam, prodaju ili servis.
- **Promena vlasnika: korak po korak:** vodič sa ekrana saobraćajne i iz ugovora o kupoprodaji vozila (overa potpisa, porez na prenos apsolutnih prava, osiguranje, MUP).
- **Potpisi u ugovorima ostaju sa tekstom:** potpisni blok i poslednji član ugovora više se ne razdvajaju na dve strane.

## v2.28.0 (2026-12-05)

- **Prozor se otvara tamo gde je zatvoren.** Stara sačuvana pozicija iz verzija 2.25 do 2.27 je pregazila tačnu, pa se prozor vraćao na ekran laptopa. Aplikacija sada sama pamti mesto i veličinu prozora, a ako taj ekran više nije priključen, prozor se otvara na glavnom ekranu.
- **Jasnija bočna traka.** Stavke su grupisane po onome što korisnik želi da uradi: „Moja lična karta“ (prijava na portale, promena PIN-a, potpis u oblaku), „Dokumenti“ (potpiši dokument, proveri potpis, ugovori, obrasci za firme) i „Za firme“ (prijava gosta, evidencija članova, upiši u formu). „Čitač“ je sada „Kartica u čitaču“, a „Elektronski potpis“ i „Provera potpisa“ su „Potpiši dokument“ i „Proveri potpis“.
- **Saobraćajna dozvola:** nove kartice imaju upisan rok sa godinom 9999, što je aplikacija prikazivala kao datum. Sada piše „Saobraćajna bez roka važenja“, a stara kartica sa datumom se više ne prikazuje kao istekla. Na ekranu saobraćajne su dugmad „Ugovor o kupoprodaji vozila“ i „Komisiona prodaja“ (vozilo je već upisano) i „Kopiraj broj šasije“.
- **Upiši u formu sa saobraćajne:** ⌃⌥V kuca i podatke vozila (registarska oznaka, marka, model, broj šasije, broj motora, godina proizvodnje, vlasnik…), sa posebnim spiskom polja i redosledom.
- **Word šabloni sa podacima vozila:** oznake kao {{registarska_oznaka}}, {{marka}}, {{broj_sasije}}, {{vlasnik}}. Podaci o osobi dolaze sa poslednje očitane lične karte, a o vozilu sa poslednje očitane saobraćajne, pa jedan dokument može da ima oboje.
- **Ćirilica:** ime čitača, izdavalac sertifikata i nazivi formata (docx, RTF, HTML) ostaju latinicom umesto da se pretvaraju u „Генериц ЕМВ“. Naslov prozora prati izabrano pismo.

## v2.27.0 (2026-12-05)

- **Članarina u evidenciji članova:** svaki član dobija datum do kog mu važi članarina. Meni „Članarina“ produžava za 1, 3, 6 ili 12 meseci (od dana posle trenutnog isteka, ili od danas ako je istekla) ili postavlja tačan datum. Kad se ubaci kartica, odmah se vidi „Članarina važi do …“ zeleno, narandžasto ako ističe za 7 dana, ili crveno „Članarina istekla“, uz zvučni signal. Nova kolona u tabeli, filter po članarini i brojači istekle i članarine koja uskoro ističe.
- **Izvoz evidencije u Excel:** dugme „Izvezi“ čuva članove ili sve njihove dolaske kao CSV tabelu, po trenutnoj pretrazi i filterima.
- **Sopstveni Word šabloni** (Obrasci za firme): firma ubaci svoj .docx sa oznakama kao {{ime}}, {{prezime}}, {{jmbg}}, {{datum_rodjenja}}, {{danas}}, a aplikacija napravi nov popunjen dokument sa podacima sa kartice. Šablon ostaje nepromenjen. Radi i kada Word podeli oznaku na više delova; nepoznate oznake aplikacija navede.
- **Kvalifikovani sertifikat i u drugim programima** (Podešavanja > Portali): kod ličnih karata sa dva sertifikata Acrobat i drugi programi vide i sertifikat za kvalifikovani potpis. Podrazumevano isključeno, jer pregledači tada pitaju koji sertifikat da koriste.
- **Moja licenca na webu:** stranica na kojoj kupac upiše ključ i vidi paket, rok i Mac na kom je ključ aktiviran, i oslobodi ključ sa Mac-a koji više ne koristi. Dugme u aplikaciji, na ekranu licence. Poruka za ključ aktiviran na drugom Mac-u sada vodi na tu stranicu.

## v2.26.1 (2026-12-05)

- **Upiši u formu:** izabrana polja se vide u jednom redu, a spisak za uključivanje, isključivanje i redosled polja otvara se dugmetom „Promeni polja“. „Probajte ovde“ je sada „Probno polje“, sa objašnjenjem čemu služi.
- **Acrobat:** potvrđeno da Acrobat Reader na Mac-u vidi sertifikat sa lične karte preko drajvera aplikacije (Mac Keychain Store).

## v2.26.0 (2026-12-05)

- **Evidencija članova** (ranije „Korisnici“): na vrhu ekrana je kartica iz čitača, sa fotografijom, imenom i podatkom da li je osoba član. Dok je ekran otvoren, dolazak člana se beleži sam čim se kartica očita, a nova osoba se upisuje dugmetom „Upiši člana“. Upisan ili zabeležen član se odmah označi u tabeli. Dugme sa ekrana kartice je premešteno ovde.
- **Obrasci za firme:** pun naziv u bočnoj traci (ranije „Obrasci“).
- **Prijava u pregledaču posle ubacivanja kartice:** drajver za karticu je odustajao posle 8 sekundi ako je aplikacija u tom trenutku čitala karticu, pa starija lična karta nije bila vidljiva u Safari-ju, Chrome-u, Brave-u i Acrobat-u dok se ne izvadi i ponovo ubaci. Drajver sada čeka do 25 sekundi, a aplikacija posle čitanja pravi pauzu da drajver dobije karticu.

## v2.25.0 (2026-12-04)

- **Evidencija korisnika (paket Poslovni):** za teretane, klubove i biblioteke. Posle očitavanja lične karte dugme „Unesi korisnika“ upisuje osobu ili beleži novi dolazak, a aplikacija odmah kaže da li je korisnik nov ili postojeći (od kada je upisan, broj dolazaka, poslednji dolazak). Ekran „Korisnici“ prikazuje sve korisnike sa fotografijama, pretragom po imenu, prezimenu, mestu i ostalim podacima, filterima po polu i periodu dolaska, statistikom (ukupno, novi ovog meseca, dolasci danas i ove nedelje, muškarci i žene, prosečne godine) i grafikonima dolazaka i starosnih grupa. JMBG se ne čuva; korisnik se prepoznaje po otisku JMBG-a.
- **Prozor u prvom planu:** pri pokretanju i pri ubacivanju kartice aplikacija dolazi ispred ostalih programa. Izuzetak: ako je ⌃⌥V korišćen u poslednjih 10 minuta ili je otvoren panel za prijavu gosta, ostaje u pozadini da ne prekida rad u drugom programu.
- **Prozor pamti mesto i veličinu** i otvara se tamo gde je zatvoren.
- **macOS 13 (Ventura):** aplikacija sada radi i na macOS 13.
- **Izveštaji:** automatski izveštaj se šalje samo za čitač koji aplikacija ne prepoznaje. Kartica koja ne odgovara ili nepoznata kartica više ne šalju izveštaj.

## v2.24.0 (2026-12-04)

- **Upiši u formu (paket Poslovni):** u bilo kom programu ili na sajtu kliknite u prvo polje formulara i pritisnite ⌃⌥V. Aplikacija ukuca podatke sa poslednje očitane kartice, polje po polje, sa Tab-om (ili Enter-om) između polja. Polja i njihov redosled se biraju na ekranu „Upiši u formu“, gde postoji i probno polje. Datumi se kucaju bez tačke na kraju. Traži dozvolu za Pristupačnost u Podešavanjima sistema, jednom.
- **ePorezi, PIN u aplikaciji:** ako polje za PIN na stranici ePorezi ostavite prazno, aplikacija traži PIN u svom prozoru, pa PIN ne prolazi kroz web stranicu.
- **README:** odeljak „Zašto ova aplikacija“ i opis novih funkcija.

## v2.23.0 (2026-12-04)

- **Obrasci za firme (paket Poslovni):** novi ekran „Obrasci“ u grupi „Za firme“ sa sedam obrazaca. Podaci sa lične karte se upisuju sami, a naziv firme i ime službenika se pamte za sledeći put.
  - Identifikacija stranke za obveznike Zakona o sprečavanju pranja novca: svi podaci sa lične karte, fotografija, datum i vreme identifikacije, ko je izvršio identifikaciju i izjava stranke da li je funkcioner.
  - Otkupni list za otkup zlata, sekundarnih sirovina i polovne robe: podaci prodavca, roba, iznos, isplata u gotovini ili na račun.
  - Pristupnica za teretane, klubove, udruženja i biblioteke, sa saglasnošću za obradu podataka. Namerno bez JMBG-a i broja lične karte.
  - Prijava kandidata za auto školu, sa kategorijom i kontaktom.
  - Prijava sezonskog radnika, sa poslom i periodom rada.
  - Ugovor o privremenim i povremenim poslovima (do 120 radnih dana u godini).
  - Komisiona prodaja vozila za auto placeve, sa podacima iz saobraćajne.
- **Uklanjanje aplikacije:** Podešavanja > Opšte > „Ukloni aplikaciju sa ovog Mac-a“. Briše drajver za karticu u pregledačima, podešavanje Firefox-a, otvaranje pri ubacivanju kartice, podešavanja i listu očitanih, a aplikaciju premešta u Kantu. Licencni ključ se oslobađa za drugi Mac, a server beleži da je aplikacija uklonjena i šalje nam obaveštenje.
- **Zaštita probe:** proba od 30 dana se vezuje za Mac na serveru i ne obnavlja se ponovnom instalacijom ni brisanjem podešavanja. Bez ijedne veze sa serverom proba traje 2 dana, a vraćanje sata unazad ne produžava ni probu ni paket.

## v2.22.0 (2026-12-03)

- **„Elektronski potpis“:** ekran za potpis dokumenata ličnom kartom se sada tako zove (ranije „Potpiši dokumente“). Državni potpis u oblaku ostaje pod „Potpis u oblaku“.
- **Izgled:** u Podešavanjima (Opšte) bira se „Kao sistem“, „Svetla“ ili „Tamna“. Podrazumevano aplikacija prati macOS.
- **Pregled proba:** uz oznaku Mac-a server sada beleži model Mac-a, verziju macOS-a i aplikacije i dan poslednjeg javljanja. Tako se vidi koliko Mac-ova je počelo probu, kome je istekla i ko ima paket. Lični podaci se ne šalju; ekran „Licenca“ to navodi.

## v2.21.0 (2026-12-03)

- **Licenca i 30 dana probe.** Svaki Mac dobija 30 dana svih funkcija. Posle toga čitanje kartica, prikaz, štampa, PDF i kopiranje ostaju besplatni zauvek, a ostalo otključava ključ za paket Lični ili Poslovni. Ekran „Licenca“ (dole u bočnoj traci) pokazuje probu ili paket, prima ključ, odjavljuje Mac radi prenosa ključa na drugi Mac i prikazuje šta je u kom paketu. Zaključane stavke imaju katanac, a njihov ekran nudi unos ključa i stranicu sa paketima. Ključ se proverava na serveru jednom, a posle radi i bez interneta (potpisan odgovor servera). Mac se prepoznaje po otisku hardverske oznake, bez ličnih podataka.
- **Podešavanja (Cmd + zarez):** pismo (latinica ili ćirilica), otvaranje aplikacije pri ubacivanju kartice, automatski izveštaji, štampa odmah po čitanju, lista očitanih i ePorezi bez SmartBox-a su na jednom mestu, u tri kartice. Iz menija File su uklonjeni; tamo ostaju izvoz u Excel i brza promena pisma (Cmd + Shift + L).
- **Novi raspored bočne trake:** „Prijava i kartica“, „Dokumenti“ i „Za firme“. „Elektronski potpis“ se sada zove „Potpis u oblaku“, a „Prijava na eUpravu“ je „Prijava na portale“. Licenca i „Predlog ili poruka“ su dole, pored dugmeta za podešavanja.
- **Firma kao ugovorna strana:** u ugovorima sa dve strane strana može da bude firma ili preduzetnik („Zastupa firmu“). Lična karta je zastupnikova, a upisuju se naziv, sedište, PIB, matični broj i funkcija zastupnika. PIB se proverava po kontrolnoj cifri.
- **Četiri nova šablona:** ugovor o delu, zakup poslovnog prostora, najam vozila (sa saobraćajnom) i saglasnost za putovanje deteta u inostranstvo. Ukupno 14 šablona.
- **Opisi na hover:** dugmad, polja, prekidači i stavke bočne trake imaju kratko objašnjenje kada se zadrži miš.

## v2.20.0 (2026-12-02)

- **ePorezi bez programa SmartBox:** dok je aplikacija otvorena, ePorezi koristi ličnu kartu preko nje, za prijavu i potpis poreskih prijava. Nije potreban SmartBox, Java ni dodatni modul. PIN se unosi na stranici ePorezi; aplikacija nikad ne koristi poslednji pokušaj. Odeljak „ePorezi“ na ekranu prijave pokazuje stanje; uključuje se i isključuje u meniju File.
- **Ispravka: kartica blokirana posle ubacivanja.** Sistemski drajver kartice je ponekad čekao karticu bez ograničenja i dugo je držao zauzetom, pa ni aplikacija ni drugi programi nisu mogli da je čitaju. Sada čeka najviše 8 sekundi, a zatim oslobađa karticu.

## v2.19.0 (2026-12-02)

- **Vremenski žig na potpisu** (podrazumevano uključeno): nezavisna služba (DigiCert, rezervno FreeTSA) potvrđuje tačno vreme potpisa, pa potpis ostaje proverljiv i posle isteka sertifikata. Šalje se samo otisak potpisa, ne i dokument. Bez interneta dokument se potpisuje bez žiga, uz napomenu.
- **Pet novih šablona ugovora:** priznanica, kapara (sa pravilima ZOO o kapari), poklon (uz napomenu o porezu na poklon), ovlašćenje za upravljanje vozilom (i u inostranstvu, sa saobraćajnom) i zapisnik o primopredaji stana (ključevi, brojila, stanje stana). Ukupno 10 šablona.
- **Ugovori:** poslednje korišćeni šablon je uvek prvi, pa vremenom na vrhu ostaju oni koje taj Mac najviše koristi.

## v2.18.3 (2026-12-02)

- Pretraga u bočnoj traci se pojavljuje tek kada lista očitanih postane duža od prostora i dobije skrol.
- Forma za poruke: „sa istog uređaja“ umesto „sa istog Mac-a“.
- Email sa ključevima: umesto spiska funkcija, svaki paket ima dugme „Šta sadrži paket …“ ka stranici o paketima; naslov bez broja ključeva.

## v2.18.2 (2026-12-02)

- Worker za poruke: šablon emaila sa licencnim ključevima (ključevi po paketima, opis paketa, uputstvo za aktivaciju, pregled porudžbine sa popustom) i zaštićena ruta za probno slanje. Ime aplikacije u emailovima više se ne piše velikim slovima. Aplikacija se ne menja.
- ROADMAP: paketi i cene, odluke o prodaji i kandidati za ime.

## v2.18.1 (2026-12-02)

- Poruke podrške: kratak naslov sa imenom pošiljaoca („Poruka od kupac“), bez dugmeta za odgovor (odgovor ide preko „Reply“), a Mac je opisan čitljivo, na primer „MacBook Air · Apple M1 (MacBookAir10,1)“, bez serijskog broja.

## v2.18.0 (2026-12-01)

- **Automatski izveštaj o nepoznatom čitaču ili kartici:** kada kartica nije prepoznata, kada ista kartica više puta ne odgovara u čitaču ili kada je na USB-u uređaj koji liči na čitač a macOS ga ne vidi, aplikacija sama šalje tehnički izveštaj (naziv čitača, ATR, odgovori kartice, USB oznake). Svaki problem se šalje jednom po Mac-u. Podaci sa kartice se ne šalju. Isključuje se u meniju File.
- **Poruke stižu pregledno:** naslov sa vrstom poruke i početkom teksta, poruka istaknuta, dugme „Odgovori“, tabela sa verzijom, Mac-om i oznakom instalacije, tehnički podaci odvojeno.
- **Repozitorijum:** iz istorije su uklonjeni keš fajl Cloudflare alata i `.DS_Store`.

## v2.17.0 (2026-12-01)

- **Čitanje kartica posle zamene:** kada sistemski drajver kartice na trenutak zauzme čitač, čitanje se ponavlja do 3 puta umesto da odmah padne. Kartica zamenjena usred čitanja više ne ostaje neočitana: svako ubacivanje ima svoj redni broj i rezultat prethodne kartice se odbacuje.
- **Ugovori:** posle upisa kartice stoji korak „Izvadite karticu“ dok se kartica ne izvadi, pa tek onda „Ubacite ličnu kartu: kupac“. Greška u čitanju i kartica koja ne odgovara se sada vide i na ovom ekranu, uz „Pokušaj ponovo“. Prijava gosta takođe prikazuje grešku.
- **Ugovori, usklađeno sa propisima:** zajam od 10.000 evra i više nosi upozorenje (solemnizacija kod javnog beležnika, isplata preko računa) i ugovor tada predviđa uplatu na račun. Kupoprodaja vozila: kupac se obavezuje da promenu vlasništva izvrši u zakonskom roku. Zakup stana: napomena o prijavi prihoda od zakupa Poreskoj upravi.
- **Provera potpisa:** kada dokument ima više potpisa, na vrhu piše koliko ih je i koji pokriva trenutnu verziju; svaki potpis ima oznaku „Važi za trenutnu verziju dokumenta“ ili „Dat na raniju verziju dokumenta“.
- **Poruke:** uz svaku poruku ide nasumična oznaka instalacije (bez ličnih podataka), vidljiva i u formi.

## v2.16.1 (2026-12-01)

- Repozitorijum: uklonjen keš fajl Cloudflare alata (`worker/.cloudflare/`) koji je slučajno ušao u v2.16.0, i dodat u `.gitignore`. Aplikacija se ne menja.

## v2.16.0 (2026-12-01)

- **Ispravka:** kartica ubačena dok je otvoren ekran „Ugovori“ (ili bilo koji drugi) ponekad nije bila pročitana, a čitač je ostajao narandžast. Promene stanja čitača se sada obrađuju tačno redom, a aplikacija na 2 sekunde poredi svoj prikaz sa stvarnim stanjem čitača i ponovo se povezuje ako se razlikuju.
- **Lista „Očitano“:** ista kartica sa istim podacima pojavljuje se samo jednom; kada se ponovo očita, ide na vrh liste. Uz vrstu dokumenta piše i vreme čitanja.
- **Zaštita potpisanog PDF-a:** prvi potpis na dokumentu ga i overava (DocMDP): sadržaj više ne sme da se menja, dozvoljeni su samo novi potpisi (na primer druge strane u ugovoru). Dokument overen bez prava na nove potpise aplikacija odbija da potpiše.
- **Provera potpisa:** verzija dokumenta u trenutku potpisa se poredi sa današnjim fajlom, strana po strana (tekst i izgled). Razlikuje se: dodat samo novi potpis, dodati komentari ili drugi podaci, menjan sadržaj strana (crveno). Prikazuje se i datum izmene upisan u fajl i da li je dokument overen.
- **Ugovori:** valuta USD (iznos slovima u američkim dolarima). Aplikacija pamti mesto zaključenja i valutu; „Potpiši dokumente“ pamti razlog potpisa.
- **Predlog ili poruka:** forma za predloge i poruke, šalje se direktno iz aplikacije. Kada čitač ili kartica nisu prepoznati, dugme „Pošalji izveštaj“ šalje tehničke podatke (čitač, ATR, odgovori kartice, USB podaci čitača), bez podataka sa kartice.

## v2.15.0 (2026-12-01)

- **Potpiši dokumente:** više dokumenata odjednom, jednim PIN-om („Potpiši sve“). Pored PDF-a prima Word (.docx, .doc), OpenDocument (.odt), RTF, TXT, Markdown i HTML: dokument se pretvara u PDF pa potpisuje. Svaka potpisana kopija se čuva pored originala i proverava. Pogrešan PIN odmah zaustavlja ceo niz, PIN se nikad ne ponavlja.
- **Prikaži potpis na stranici** (podrazumevano uključeno): pečat sa imenom, datumom i vrstom potpisa, dole desno na poslednjoj strani. Vidi se u svakom programu i na papiru, a ulazi u potpisani sadržaj.
- **Ugovori:** pet šablona (kupoprodaja vozila, kupoprodaja stvari, zakup stana, zajam novca, punomoćje). Ubacite kartice bilo kojim redom; strane i vozilo se upisuju sami, uz prikaz koraka. Iznos se ispisuje i slovima. Upozorenje ako prodavac nije vlasnik upisan u saobraćajnoj. Štampa u potrebnom broju primeraka, PDF i pregled.
- **Prijava gosta:** podaci sa lične karte redom kojim ih traži forma eTurista. Klik kopira podatak i označava sledeći. Plutajući prozor ostaje iznad pregledača i ne preuzima fokus.
- „Štampaj odmah po čitanju kartice“ radi samo na ekranu čitača, pa ugovori i prijava gosta ne štampaju kartice.

## v2.14.0 (2026-12-01)

- Nova opcija „Štampaj odmah po čitanju“ (ispod dugmeta „Štampaj“ i u meniju File). Kada je uključena, svaka ubačena kartica se odmah štampa na podrazumevanom štampaču, bez klika i bez prozora za štampu. Namenjeno šalterima i kancelarijama koje štampaju svaku karticu. Ako Mac nema podrazumevani štampač, otvara se uobičajeni prozor za štampu.

## v2.13.2 (2026-12-01)

- Keychain: Safari pamti jednu ličnu kartu za prijavu, vlasnikovu (prva očitana na ovom Mac-u). Čitanje kartica drugih ljudi (klijenti, gosti) više nikad ne dira keychain, pa macOS ne traži lozinku ni kada se u toku dana očita mnogo različitih kartica.
- Na ekranu prijave piše koju karticu Safari koristi, uz dugme „Koristi karticu: …“ za promenu na karticu iz čitača. Chrome, Brave i Edge i dalje rade sa bilo kojom karticom, bez keychain-a.

## v2.13.1 (2026-12-01)

- Bočna traka: „Alati“ su iznad liste „Očitano“ i ostaju na mestu, a lista očitanih ima svoj skrol. Ikonice su poravnate.
- Posle potpisa piše „Uspešno potpisano“ i šta je aplikacija proverila, koja je potpisana kopija, a da je original ostao nepromenjen. Dugmad otvaraju potpisanu kopiju i tako se i zovu.
- Keychain: izbor sertifikata za Safari se upisuje samo kada se ubaci druga kartica. Ranije se upisivao posle svakog čitanja, pa je macOS posle svakog ažuriranja tražio lozinku keychain-a.
- Ćirilica: imena programa sa padežnim nastavkom (Finderu, Safariju) ostaju latinicom.

## v2.13.0 (2026-12-01)

- Pismo cele aplikacije: izbor „Ćirilica / Latinica“ sada menja ceo interfejs, podatke sa kartice, štampu i PDF. Isto podešavanje je i u meniju (Ćirilica). Imena programa (Safari, Firefox, ConsentID…), adrese sajtova i imena fajlova ostaju latinicom. Kopiranje podataka kopira ih onako kako piše na ekranu.
- Kada se ubaci kartica, aplikacija se otvara i dolazi u prvi plan i kada već radi u pozadini, pa se odmah vidi da čita karticu. Isključuje se u meniju „Otvori aplikaciju kada se ubaci kartica“.
- Broj preostalih PIN pokušaja se vidi za karticu koja je u čitaču i kada se otvori iz liste „Očitano“. Čitanje brojača i sertifikata pokušava ponovo dok drajver ne oslobodi čitač, i jedno ne zavisi od drugog.
- „Isprazni listu“ više ne sklanja karticu koja je trenutno u čitaču.
- Na ekranu prijave ceo red „Firefox (opciono)“ otvara i zatvara odeljak. Uz sistemski drajver piše preporuka pregledača i zašto Firefox ide posebno.
- Za potpis PDF-a aplikacija bira kvalifikovani sertifikat kada kartica ima dva.

## v2.12.0 (2026-12-01)

- Novi ekran „Potpiši PDF“: potpis PDF-a sertifikatom sa lične karte, direktno u aplikaciji. Tri koraka: dokument, lična karta, PIN. Original ostaje nepromenjen, a potpisana kopija se čuva pored njega kao „ime-potpisan.pdf“.
- Potpis je u PAdES formatu (ETSI.CAdES.detached), koji prepoznaju Adobe Reader i ostali alati. Dodaje se kao nov potpis, pa raniji potpisi u dokumentu ostaju važeći.
- Kada kartica ima dva sertifikata, aplikacija bira onaj namenjen potpisu. Ako sertifikat nema tu namenu, aplikacija to jasno kaže i predlaže potpis u oblaku.
- PIN se unosi u aplikaciji i nikad se ne šalje kartici kada je ostao samo jedan pokušaj.
- Posle potpisa aplikacija sama proverava potpisan fajl pre čuvanja.
- Ekran „Elektronski potpis“ ima prečicu ka potpisivanju ličnom kartom.

## v2.11.0 (2026-12-01)

- Novi ekran „Provera potpisa“: prevucite potpisan PDF i aplikacija pokazuje ko ga je potpisao, kada, ko je izdao sertifikat i da li je dokument menjan posle potpisa. Radi i za PDF sa više potpisa i za vremenske žigove.
- Prepoznaje kvalifikovane izdavaoce iz Srbije: MUP (lična karta, sertifikati CA 3 i CA 4), Kancelariju za IT i eUpravu (potpis u oblaku) i Poštu. Sertifikati su preuzeti sa njihovih zvaničnih sajtova i provereni po objavljenim otiscima.
- Jasne poruke za svaki slučaj: potpis ispravan, dokument menjan posle potpisa, dokument dopunjen posle potpisa, izdavalac nepoznat, sertifikat opozvan ili istekao posle potpisa.
- Provera koristi samo macOS (CMS i SecTrust), bez dodatnih programa. Opoziv sertifikata se proverava preko interneta kada je veza dostupna.

## v2.10.0 (2026-12-01)

- Ekran lične karte ima novi deo „Prijava na eUpravu“: do kada važi sertifikat na čipu i koliko je PIN pokušaja preostalo. Podaci se čitaju direktno sa kartice; brojač PIN-a se čita bez trošenja pokušaja.
- Upozorenje pre isteka: 30 dana pre isteka sertifikata aplikacija prikazuje upozorenje i objašnjava gde se produžava. Dugme „Podseti me pre isteka“ zakazuje macOS obaveštenja 30 i 7 dana pre isteka, i kada je aplikacija zatvorena.
- Kada ostanu 2 ili 1 PIN pokušaj, ili kada je PIN zaključan, aplikacija objašnjava šta to znači i šta da se uradi.
- Na ekranu „Elektronski potpis“ je novi vodič „Šta mi treba?“ za najčešće probleme: potpis telefonom bez čitača, promena telefona, greška u aplikaciji ConsentID, dugme za potpis koje ne reaguje, istekao sertifikat, zaključan PIN, rad bez čitača.
- Sertifikati se čuvaju u listi očitanih, pa se rok vidi i kasnije, bez kartice u čitaču.

## v2.9.3 (2026-12-01)

- Ispravka: duga lista „Očitano“ se prikazivala preko broja verzije i dugmeta za ažuriranje na dnu leve kolone. Podnožje sada ima svoju pozadinu, pa se lista završava iznad njega.

## v2.9.2 (2026-12-01)

- Lista „Očitano“ ima dugme „Isprazni“ u zaglavlju. Pre brisanja aplikacija traži potvrdu, jer obrisana lista ne može da se vrati.
- Desni klik na očitani dokument nudi „Ukloni sa liste“ (samo taj dokument) i „Isprazni listu…“.

## v2.9.1 (2026-11-30)

- Ispravka: posle ažuriranja macOS je tražio lozinku keychain-a za „https://prijavas.eid.gov.rs/“. Aplikacija sada ima stalan identitet potpisa (po ID-ju aplikacije umesto po otisku build-a), pa keychain prepoznaje i nove verzije. Posle ove verzije prozor se pojavljuje još jednom; izaberite „Always Allow“.

## v2.9.0 (2026-11-30)

- Aplikacija se sama otvara kada se ubaci kartica, i kada je bila zatvorena. Radi preko malog pozadinskog procesa `citac-licne-karte-macos-card-watcher` (LaunchAgent `rs.citac-licne-karte-macos.card-watcher`), koji samo čeka događaj iz čitača i ne troši bateriju. Ako je aplikacija već otvorena, ne izlazi ispred drugih prozora. Isključuje se u meniju File, stavka „Otvori aplikaciju kada se ubaci kartica“.
- Ispravka: aplikacija povremeno nije reagovala (točkić za učitavanje). Provera stanja drajvera i Firefox-a i traženje sertifikata u keychain-u sada rade u pozadini, ne na glavnoj niti.

## v2.8.0 (2026-11-30)

- Nov ekran „Elektronski potpis“: vodi kroz besplatan kvalifikovani potpis u oblaku (cloud.eid.gov.rs), uz korake za prvo podešavanje i za potpisivanje. Prijava tamo radi ličnom kartom preko aplikacije ili aplikacijom ConsentID.
- Stavke u levoj traci imaju meko isticanje na prelazu mišem.

## v2.7.0 (2026-11-30)

- Ekran „Prijava ličnom kartom“ prerađen: prijava radi u svakom pregledaču, a Firefox je opcioni deo. Portali (eUprava, ePorezi, eFaktura, eID) se otvaraju u podrazumevanom pregledaču.
- „Bez prozora za izbor sertifikata“ je podrazumevano uključeno i posle svakog čitanja lične karte se usmerava na sertifikat te kartice.
- ePorezi dodat među portale: prijava kvalifikovanim sertifikatom ide preko eid.gov.rs.
- Lista očitanih: pretraga (ime, JMBG, adresa, broj dokumenta; latinica nalazi i ćirilicu) i čuvanje do kraja dana. Liste od prethodnih dana se brišu pri pokretanju. Isključuje se u meniju „Čuvaj listu očitanih do kraja dana“.
- Nova dugmad sa mekim hover efektom (posvetljenje, blaga senka, 0,3 s) i reakcijom na pritisak. Glavno dugme je uvek plavo.
- „Pismo štampe“ umesto „Štampa“, sa objašnjenjem na prelazu mišem.
- Zdravstvena knjižica: link vodi na novu RFZO stranicu za proveru overe, uz dugmad za kopiranje broja kartice i LBO-a.

## v2.6.0 (2026-11-30)

- Prijava bez izbora sertifikata: nov prekidač na ekranu „Prijava na eUpravu“. Za eid.gov.rs upisuje automatski izbor sertifikata sa lične karte za Brave, Chrome, Edge i Vivaldi (pravilo `AutoSelectCertificateForUrls`) i za Safari (keychain identity preference). Pregledač posle toga traži samo PIN.
- Drajver na karticama sa dva sertifikata nudi samo sertifikat za prijavu. Sertifikat za kvalifikovani potpis (non-repudiation) se ne prikazuje u pregledačima.
- Uzak prozor: „Sačuvaj PDF“ i „Kopiraj sve“ postaju ikone, a izbor pisma „Ćir / Lat“, umesto skraćenih natpisa.

## v2.5.0 (2026-11-30)

- Deo za ažuriranje je zakačen na dno leve strane i uvek je iste visine: status u prvom redu, dugme u drugom.
- Kada se kartica izvadi ili se čitač isključi, desni deo se prazni i prikazuje uputstvo za ubacivanje kartice. Očitani dokumenti ostaju u listi „Očitano“ levo.

## v2.4.0 (2026-11-30)

- Ažuriranje bez lozinke: aplikacija pripada korisniku, pa „Ažuriraj“ i komanda iz Terminala menjaju aplikaciju bez lozinke kad je Firefox već podešen. Lozinka se traži samo za prvo podešavanje Firefox-a ili novi modul.
- Kada je lozinka potrebna, „Ažuriraj“ prikazuje macOS prozor za lozinku i nastavlja.
- `install.sh` posle instalacije kao administrator vraća vlasništvo nad aplikacijom korisniku.
- Ispravka: ako preuzimanje sa GitHub-a ne uspe, ažuriranje to prijavljuje umesto da tiho ponovo otvori staru verziju.
- Za razvoj: `deploy-local.sh` instalira novi build na ovaj Mac, a `--auto-update` pokreće isto ažuriranje kao dugme.

## v2.3.0 (2026-11-30)

- Čitanje saobraćajne dozvole sa čipom: registarska oznaka, vlasnik, korisnik, podaci o vozilu (marka, model, šasija, motor, mase, gorivo, mesta) i rok važenja. Štampa, PDF i CSV rade kao za ličnu kartu.
- Upozorenje za istek važi i za saobraćajnu dozvolu.
- Protokol i BER format preuzeti iz projekta Baš Čelik (MIT). Samoprovera pokriva saobraćajnu na virtuelnoj kartici; prava saobraćajna još nije testirana.

## v2.2.0 (2026-11-30)

- Dugme „Proveri ažuriranja“ je stalno vidljivo u bočnoj traci (sekcija „Aplikacija“), a stavka „Proveri ažuriranja…“ je i u meniju aplikacije.
- Provera nove verzije na GitHub-u prikazuje stanje: provera u toku, najnovija verzija, nova verzija, greška bez interneta.
- Kada postoji nova verzija: dugme „Ažuriraj“ i „Šta je novo“ sa beleškama iz GitHub release-a.
- Automatska provera pri pokretanju i kada se aplikacija vrati u prvi plan posle 6 sati.
- Ispravka: ažuriranje iz aplikacije više ne gasi aplikaciju pre ponovnog otvaranja.
- Bočna traka je uvek otvorena pri pokretanju.

## v2.1.1 (2026-11-30)

- Ispravka važna za bezbednost PIN-a: drajver za Safari, Chrome i Brave sada pre slanja PIN-a sam bira aplikaciju za potpis na kartici. U v2.1.0 je PIN mogao da ode dok je na kartici bila izabrana aplikacija sa ličnim podacima (na primer posle čitanja u aplikaciji), pa ga je kartica odbijala i trošila pokušaj.
- Drajver nikad ne šalje PIN kada je kartici ostao jedan pokušaj ili nijedan. Poslednji pokušaj uvek ostaje korisniku, za Firefox ili za promenu PIN-a u aplikaciji.
- Kada izbor aplikacije na kartici nije više važeći, drajver ponovo traži PIN, umesto da prijavi grešku.

## v2.1.0 (2026-11-29)

- Prijava ličnom kartom u Safari-ju, Chrome-u i Brave-u: aplikacija sada nosi sistemski drajver za karticu (CryptoTokenKit ekstenzija, ad-hoc potpis, bez Apple Developer naloga).
- Drajver čita sertifikate i ključeve iz PKCS#15 dela kartice, traži PIN preko macOS prozora i potpisuje na kartici. Padding (PKCS#1 v1.5 i PSS za TLS 1.3) radi macOS.
- `install.sh` registruje drajver za korisnika, a aplikacija ga registruje i pri svakom pokretanju.
- Ekran „Prijava na eUpravu“ prikazuje i stanje sistemskog drajvera.
- `--probe` režim: čita pravu karticu i ispisuje samo nazive polja i maskirane vrednosti, za podršku korisnicima.
- Potvrđeno na pravoj kartici (ATR "SCE 8.0-C2V0"): čitanje svih polja i fotografije, provera PIN brojača, macOS dodaje token sa sertifikatom sa kartice.

## v2.0.0 (2026-11-29)

- Nova Mac aplikacija **Čitač lične karte** (Apple Silicon i Intel, macOS 14+), instalira se istom komandom iz Terminala.
- Čita ličnu kartu (sve vrste od 2008, uključujući kartu za strance i dozvolu za boravak) i zdravstvenu knjižicu čim se kartica ubaci. Svaki korak čitanja se vidi na ekranu.
- Štampa i PDF u rasporedu zvaničnog izveštaja, nazivi polja na ćirilici ili latinici.
- Kopiranje podataka jednim klikom, lista očitanih dokumenata i izvoz u Excel (CSV).
- Upozorenje kada dokument uskoro ističe ili je istekao.
- Provera i podešavanje Firefox-a za eUpravu i eFakturu jednim klikom, uz dugmad za portale.
- Promena PIN-a lične karte sa prikazom preostalih pokušaja.
- Provera nove verzije i ažuriranje iz aplikacije.
- `install.sh` preuzima aplikaciju iz GitHub release-a, proverava SHA-256 otisak i potpis, pa podešava Firefox. Modul srb-id-pkcs11 v0.6.0 je sada deo aplikacije.
- Protokol kartica preuzet iz projekta Baš Čelik (MIT), licence u `LICENSE-THIRD-PARTY.txt`.
- Dodat `ROADMAP.md` sa planom za prijavu u Safari-ju, Chrome-u i Brave-u.

## v1.0.2 (2026-11-29)

- Repozitorijum preimenovan iz `licna-karta-mac` u `citac-licne-karte-macos`.
- README: komanda za instalaciju koristi novu adresu. Stara adresa i dalje radi preko GitHub preusmerenja.
- Skripta nije menjana.

## v1.0.1 (2026-11-23)

- README: dodat spisak testiranih čitača i kartica.
- Potvrđeno da radi sa Realtek čitačem (USB `0bda:0165`) i Gemalto ličnom kartom. Modul čita token i oba sertifikata (Auth i Sign).
- Skripta nije menjana.

## v1.0.0 (2026-11-11)

- Prva verzija: instalacija jednom komandom u Terminalu.
- Instalira Firefox ako nedostaje i proverava njegov potpis.
- Preuzima srb-id-pkcs11 v0.6.0 za Apple Silicon ili Intel, uz proveru SHA-256 otiska.
- Dodaje modul "Licna karta" u Firefox preko sistemske politike, bez brisanja postojećih politika.
