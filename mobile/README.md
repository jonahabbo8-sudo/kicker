# Kicker pour iPhone

App iPhone de Kicker (Capacitor), avec le widget « Prochaine soirée » et l'ajout à l'agenda.

- `ios/App/App/KickerNative.swift` : lien entre l'app, le widget et l'agenda
- `ios/App/KickerWidget/KickerWidget.swift` : le widget
- `ios/App/Shared/NextGame.swift` : la soirée partagée entre l'app et le widget

## Mettre à jour l'app après un changement du site
Il faut Node 24 ou plus : `npm install`, puis `npm run sync`.

## Kicker+ par l'App Store
- Produits : `com.kickergame.app.plus.month` et `com.kickergame.app.plus.year`
- `ios/App/App/KickerStore.swift` : achat, restauration, gestion (StoreKit 2)
- `supabase/functions/apple` : vérifie les achats et reçoit les notifications d'Apple (V2)
- Adresse des notifications (production et sandbox) : `https://qswhsawqhesobdyqcnvq.supabase.co/functions/v1/apple`

## Reste à faire avant l'App Store
Essai sur un vrai iPhone, achat de test en sandbox, notifications iPhone, fiche et captures.
