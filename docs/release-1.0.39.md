# SalaTime 1.0.39 — calculateur de zakat et calendrier hégirien

Android : `1.0.39+49`. iOS : `1.0.39 (49)`.

## Contenu

- **Calculateur de zakat** (PR #7) : écran unique en rubriques dépliables avec
  sous-totaux et explications, total, nisab et zakat en direct. Nisab sur
  595 g d'argent (par défaut) ou 85 g d'or au prix du jour, or en grammes par
  carat ou en valeur, rappel du hawl, avis majoritaire des écoles par défaut.
- **Calendrier hégirien** (PR #8) : entrée dans les catégories, ouverture depuis
  la date de l'accueil, grille mensuelle et ajustement par pays.
- **Shorebird retiré** : plus de `shorebird.yaml` ; build Android avec
  `flutter build appbundle --release`.
- Aucune nouvelle autorisation ni collecte de données personnelles.

## Publication

- Base : 1.0.38 (48) en vente sur l'App Store.
- iOS : `ios-release.yml` avec 1.0.39 / 1.0.38 / 49.
- Android : `flutter build appbundle --release`, `verify_aab.py`,
  `publish_play.py preflight|publish|verify`.
