Test fixtures for the self-test (build.sh). Everything here is made up:
- root.der, int.der: test CA (\"Test Root CA\", \"Test Gradjani CA\")
- user.der, test-signer-key.der: test signer \"Petar Petrovic TEST\" and its private key (test only, never trusted anywhere)
- plain.pdf (xref table), objstm.pdf (xref stream + object streams): unsigned
- signed-pades.pdf, signed-twice.pdf, modified-after.pdf, tampered.pdf: verification cases
