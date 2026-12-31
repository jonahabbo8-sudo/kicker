# Kicker pour iPhone

App iPhone de Kicker (Capacitor), avec le widget « Prochaine soirée » et l'ajout à l'agenda.

- `ios/App/App/KickerNative.swift` : lien entre l'app, le widget et l'agenda
- `ios/App/KickerWidget/KickerWidget.swift` : le widget
- `ios/App/Shared/NextGame.swift` : la soirée partagée entre l'app et le widget

## Mettre à jour l'app après un changement du site
Il faut Node 24 ou plus : `npm install`, puis `npm run sync`.

## Reste à faire avant l'App Store
Suppression du compte dans l'app, achat Kicker+ par Apple, notifications iPhone, fiche et captures.
Tant que l'achat Apple n'est pas branché, l'app iPhone ne propose pas Kicker+ à la vente.
