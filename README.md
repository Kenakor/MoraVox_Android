# MoraVox pour Android

Lecteur vocal hors ligne (voix Piper via sherpa-onnx), version Android de MoraVox PDF.

## Installer sur le téléphone
1. Sur le téléphone, ouvre l'onglet **Releases** de ce dépôt (connecté à GitHub).
2. Télécharge `MoraVox-N.apk` (le plus grand numéro).
3. Ouvre le fichier et autorise l'installation depuis cette source si Android le demande.

L'APK est construit automatiquement par GitHub Actions à chaque envoi sur `main`
(onglet **Actions**). Rien à installer sur le PC.

## État
Import de PDF (texte et scans, OCR hors ligne), lecture surlignée avec deux voix,
écran éteint, minuterie de sommeil, carnet exportable, statistiques, sauvegarde et
restauration par fichier (Réglages → Sauvegarde). Rien ne passe par Internet.

## Signature
La clé est créée automatiquement au premier build après l'ajout du secret
`KEYSTORE_PASSWORD`, puis rangée chiffrée dans `android/moravox.jks.enc`.
Garde ce mot de passe : sans lui, il faudra désinstaller l'appli une fois.
