# Mystify per iPhone (file locali)

## Con un Mac
1. `brew install xcodegen`, poi `xcodegen generate` in questa cartella.
2. Apri `Mystify.xcodeproj`, scegli il tuo Apple ID in Signing e premi Run con l'iPhone collegato.

## Solo con Windows
1. Carica tutta la cartella (anche `.github`) in un repository GitHub.
2. In Actions apri il workflow `ipa` e scarica `Mystify-ipa`.
3. Installa `Mystify.ipa` con Sideloadly o AltStore (Apple ID gratuito: da rinnovare ogni 7 giorni).
