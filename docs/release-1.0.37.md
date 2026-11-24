# SalaTime 1.0.37 — stabilité, hors ligne et performances

Android : `1.0.37+47`. iOS : `1.0.37 (47)`.

## Contenu

- **SALAMTIME-J** (erreurs non gérées lors du recalcul d'alarmes après un
  changement de réglage) : les appels de rafraîchissement d'alarmes depuis les
  réglages passent par `refreshAfterChange` afin de journaliser sans faire
  remonter d'exception non gérée dans Sentry.
- **Horaires de prière et recherche de villes** : analyse robuste des horaires
  (valeurs nulles/polaires/après minuit), libération propre des contrôleurs et
  recherche en ligne avec client partagé, délai maximal de 10 s et garde de
  génération.
- **Hadiths et mosquées proches** : cache par langue, suppression du double
  téléchargement arabe, décodage UTF-8 explicite, attribution OSM conforme,
  User-Agent `net.salatime.app` et bascule prioritaire vers le miroir Overpass
  France.
- **Audio, Qibla, Zakat et mode hors ligne** : suppression du `Get.back()`
  intempestif en fin de lecture audio, distinction capteur/GPS sur la boussole
  avec bouton vers les réglages, calcul Zakat exact au seuil Nisab (`>=`),
  accès hors ligne à l'onglet Plus et affichage des horaires locaux sur l'accueil
  classique.
- **Autonomie** : mise en pause des compteurs 1 seconde lorsque l'application
  passe en arrière-plan (`WidgetsBindingObserver`).
- Aucune nouvelle autorisation ni collecte de données personnelles.

## Publication

- Base vérifiée : 1.0.36 (46) publiée sur Google Play et en vente sur
  l'App Store.
