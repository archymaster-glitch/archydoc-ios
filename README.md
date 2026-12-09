# ARCHYDOC pour iPhone (lecture de la puce NFC)

Projet Swift (iOS 15 ou plus récent) : il affiche l'interface ARCHYDOC dans une vue web et lit les puces des passeports et cartes d'identité électroniques avec la bibliothèque libre [NFCPassportReader](https://github.com/AndyQ/NFCPassportReader). Il faut un iPhone 7 ou plus récent : le simulateur n'a pas de NFC.

Ce code n'a pas pu être compilé dans l'environnement de développement (pas de Mac). Prévoyez une compilation et un test sur un vrai iPhone avant toute diffusion.

## Compiler sur un Mac

Prérequis : macOS avec Xcode 15 ou plus récent, et un compte Apple (gratuit pour tester sur son propre iPhone, programme Apple Developer à 99 $ par an pour TestFlight et l'App Store).

```bash
brew install xcodegen
cd mobile/ios
xcodegen generate          # crée ARCHYDOC.xcodeproj et télécharge NFCPassportReader
open ARCHYDOC.xcodeproj
```

Dans Xcode : cible ARCHYDOC > Signing & Capabilities, choisissez votre équipe (Team) et, si besoin, changez le Bundle Identifier (`fr.arche.archydoc`). Vérifiez que la capacité « Near Field Communication Tag Reading » est présente. Branchez l'iPhone, sélectionnez-le, puis Product > Run.

## Changer l'adresse du serveur

Clé `ArchydocStartURL` dans `ARCHYDOC/Info.plist`. Le pont NFC (`archyChip`) n'accepte que les messages de ce domaine.

## App Store

Product > Archive, puis Distribute App > App Store Connect. L'application ajoute la lecture NFC à l'interface web, ce qui va au-delà d'un site reconditionné (règle 4.2). Dans la fiche App Store, renseignez la confidentialité : photo de la puce traitée sans stockage, aucun suivi.
