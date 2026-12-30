# SalaTime 1.0.40 — lien vers HadithShare

Android : `1.0.40+50`. iOS : `1.0.40 (50)`.

## Contenu

- Entrée **HadithShare** dans le menu « Plus » : fiche Google Play sur Android,
  fiche App Store sur iOS (PR #10).
- Aucune nouvelle autorisation ni collecte de données personnelles.

## Publication

- Base : 1.0.39 (49).
- iOS : build 50 envoyé sur TestFlight, puis `ios-release.yml` avec
  1.0.40 / 1.0.39 / 50, `submit_to_app_store` et `resume_submission`.
- Android : `flutter build appbundle --release`, `verify_aab.py`,
  `publish_play.py preflight|publish|verify`.
