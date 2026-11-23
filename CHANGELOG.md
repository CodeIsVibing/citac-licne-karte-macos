# Changelog

## v1.0.1 (2026-11-23)

- README: dodat spisak testiranih čitača i kartica.
- Potvrđeno da radi sa Realtek čitačem (USB `0bda:0165`) i Gemalto ličnom kartom. Modul čita token i oba sertifikata (Auth i Sign).
- Skripta nije menjana.

## v1.0.0 (2026-11-11)

- Prva verzija: instalacija jednom komandom u Terminalu.
- Instalira Firefox ako nedostaje i proverava njegov potpis.
- Preuzima srb-id-pkcs11 v0.6.0 za Apple Silicon ili Intel, uz proveru SHA-256 otiska.
- Dodaje modul "Licna karta" u Firefox preko sistemske politike, bez brisanja postojećih politika.
