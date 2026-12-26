# Oupi · appli Flutter

Prototype de l’appli éducative Oupi pour les 3-5 ans (iOS et Android). Le design de référence est le GDD du 4 nov. 2026 et le dashboard du projet : https://claude.ai/artifact/MPjhKJcUmb2bVg5JeqAoaa

## Lancer

```sh
flutter pub get
flutter test          # règles, catalogue, contrôle parental, parcours d’accueil
flutter run           # sur l’émulateur Android ou un appareil branché
```

Outils installés sur ce PC : Flutter dans `C:\dev\flutter`, Java 17 dans `C:\dev\jdk-17`, SDK Android dans `%LOCALAPPDATA%\Android\Sdk`. Le projet est dans un chemin sans espace ni accent, car Gradle plante souvent sinon sous Windows.

Sur le Mac : Flutter stable dans `~/development/flutter` (ajouter `export PATH="$HOME/development/flutter/bin:$PATH"` au `~/.zshrc`), Xcode 26 et le simulateur iPhone. Pas de CocoaPods : les plugins iOS passent par Swift Package Manager (`flutter config --enable-swift-package-manager`). Le SDK Android n'est pas encore installé sur le Mac.

## Architecture hexagonale

Le domaine ne dépend ni de Flutter ni du stockage. Les écrans ne parlent qu'à `AppState`, qui appelle des cas d'usage, qui parlent à des ports. Les adaptateurs ne sont branchés qu'au démarrage, dans `main.dart`.

```
lib/
├── domain/                      Dart pur, testable sans Flutter
│   ├── entities/                Episode, Catalog, ParentalSettings, ViewingHistory, Interactions
│   ├── rules/                   ViewingRules (verrou > dodo > limite, réveil par le parent), ParentGateChallenge, CatalogIntegrity
│   ├── ports/                   CatalogRepository, SettingsRepository, HistoryRepository, Clock
│   └── usecases/                BootstrapApp, StartEpisode, FinishEpisode, UpdateSettings, ResetApp, ScreenTimeReport
├── application/                 AppState (façade ChangeNotifier pour les widgets), AppScope, SerialQueue
├── infrastructure/              adaptateurs des ports
│   ├── assets/                  AssetCatalogRepository + mapping JSON
│   ├── persistence/             SharedPrefs{Settings,History}Repository (mêmes clés que le prototype), StorageSchema
│   ├── memory/                  dépôts en mémoire pour les tests
│   └── clock.dart               SystemClock, FakeClock
├── presentation/                écrans, widgets, thème, navigation, responsive.dart
└── main.dart                    racine de composition
```

Règles de dépendance : `presentation → application → domain ← infrastructure`. Rien dans `domain/` n'importe `package:flutter`. Pour changer de stockage (fichier, base locale, nuage) ou de source de catalogue (en ligne), on écrit un nouvel adaptateur et on le branche dans `main.dart` : les écrans et les règles ne bougent pas.

### Garanties du back-end

- **Écritures en file.** Toutes les modifications d'état passent par `SerialQueue`, l'une après l'autre, à partir de l'état le plus récent. Un double appui ne contourne pas la limite du jour, et deux réglages changés coup sur coup se cumulent. L'état en mémoire ne change qu'après une écriture réussie.
- **Invariants dans les entités.** `ParentalSettings` borne la limite (1 à 3) et l'heure du dodo (17 h à 21 h), même si le stockage est corrompu.
- **Contenu vérifié.** `CatalogIntegrity` contrôle le catalogue (identifiants et numéros uniques, famille connue, durée plausible) et les pauses tactiles (au moins une bonne réponse, zones dans l'image, instant dans l'épisode). L'adaptateur écarte ce qui est invalide et le signale en debug, sans jamais empêcher l'appli de démarrer. Les interactions sont lues une seule fois.
- **Stockage tolérant et versionné.** Une valeur du mauvais type ou un historique abîmé sont ignorés, le reste est gardé. `StorageSchema` pose un numéro de version au démarrage ; pour changer de format, on ajoute une étape de migration.
- **Tests.** `test/backend_test.dart` couvre la concurrence, les invariants, l'intégrité du contenu, la tolérance des adaptateurs et la migration.

## Responsive

L'appli reste à l'horizontale, sur téléphone et tablette. Chaque écran se construit à partir de `Layout` (`lib/presentation/responsive.dart`) et d'un `LayoutBuilder` : tailles en proportion de la hauteur et de la largeur, jamais en pixels fixes.

- `Layout.screenClass` (compact, medium, expanded) selon le côté le plus court, `isPortrait`, `isNarrow`.
- `Layout.scale` met les tailles à l'échelle (1 sur un iPhone à l'horizontale, jusqu'à 1,5 sur grand écran) ; `textScale` agrandit doucement les textes sur tablette en respectant le réglage d'accessibilité.
- `characterHeight()` borne un personnage par la hauteur **et** la largeur disponibles.
- Les rangées deviennent des colonnes quand l'écran est étroit (`AdaptiveFlex`) ; les listes horizontales deviennent des grilles en portrait ; le rail de l'espace parents devient une rangée d'onglets.
- `test/responsive_test.dart` monte chaque écran sur huit tailles d'écran (téléphones, tablettes, portrait, grand écran) et échoue au moindre débordement.


## Ce que fait le prototype

| Écran (GDD §9) | Fichier | État |
|---|---|---|
| Onboarding parent | `lib/presentation/screens/onboarding_screen.dart` | Philosophie, visionnage accompagné, limite par jour et heure du dodo |
| Accueil | `lib/presentation/screens/home_screen.dart` | Toute la bande au parc en vidéo qui boucle (Oupi fait coucou et danse, Lala se balance, Totu sur le toboggan, Ibou salue), badges sans texte posés autour des personnages, accès parents discret |
| Épisodes | `lib/presentation/screens/episodes_screen.dart` | Cartes bonbons dans le parc, rangées par couleur de thème, pousse sur les vus, cadenas doux |
| Lecteur | `lib/presentation/screens/player_screen.dart` | Plein écran, un badge pause discret, pas de barre de progression, pauses tactiles |
| Écran de repos | `lib/presentation/screens/rest_screen.dart` | Parc de nuit, Oupi (et Lala) dorment sur un nuage, badge maison de nuit |
| Musique | `lib/presentation/screens/music_screen.dart` | Juke-box pour les abonnés, cadenas en gratuit. Une vignette par chanson (carte blanche, personnage qui sort du cadre, titre, durée, badge lecture). « Les couleurs » (épisode 1) se joue d’un toucher ; les autres sont « Bientôt » |
| Exercices | `lib/presentation/screens/exercises_screen.dart`, `lib/presentation/screens/games/` | Quatre mini-jeux liés aux épisodes gratuits (couleurs, formes, chiffres, émotions), 5 manches chacun, sans lecture ni score : une erreur fait juste réessayer, la fin est un « Bravo ! » calme. Logique pure dans `lib/domain/games/`. Gratuits, hors limite d’épisodes, fermés pendant le dodo |
| Galerie souvenirs | `lib/presentation/screens/gallery_screen.dart` | Les photos des créations prises par le parent, en grands polaroïds ; un toucher les ouvre en grand. L’enfant ne peut ni ajouter ni supprimer |
| Contrôle parental | `lib/presentation/screens/parent_gate_screen.dart` | « Écris en chiffres : quarante-sept » |
| Espace parents | `lib/presentation/screens/parent_space_screen.dart` | Une couleur et un bandeau illustré par rubrique (temps d’écran, activités, mur des trésors, repères, pourquoi Oupi, abonnement, réglages) ; carte « Mode dodo » de nuit pour réveiller Oupi |
| Il fait dodo | `lib/presentation/screens/sleep_screen.dart` | Parc de nuit, Oupi dort sur un nuage qui flotte ; on n’en sort qu’avec le code parent |

**Design** : tous les écrans de l’enfant se passent dans le même parc en feutrine, de jour ou de nuit (`lib/presentation/widgets/scenery.dart`). Les boutons sont des badges illustrés qui flottent et rebondissent (`BadgeButton`, `lib/presentation/widgets/premium.dart`) ; les cartes ont la même finition (`CandyFace`, `lib/presentation/widgets/candy.dart`). Les visuels viennent de Higgsfield, à partir des planches validées ; les détourages se font avec `tool/Cutout.cs` (personnages sur fond clair), `tool/KeyCutout.cs` (fond uni) et `tool/DiffCutout.cs` (par différence avec le même décor sans personnages). Les vignettes de chansons (`lib/presentation/widgets/song_art.dart`) suivent la maquette de l’utilisateur : carte blanche, décor dans la fenêtre, personnage détouré qui sort par le haut et danse pendant la chanson, titre, durée et badge lecture ; `test/render_song_art_test.dart` en tire un PNG. Les images générées que l’appli n’utilise plus sont rangées dans `design/assets-hors-appli/`, hors de l’appli.

Les écrans parents (onboarding, espace parents) suivent la charte du dashboard : fond crème, abricot, sauge et bleu des yeux d’Oupi, titres en Fredoka, texte en Nunito, cartes à ombre chaude et couture en pointillés de la feutrine. Leurs briques sont dans `lib/presentation/widgets/parent_ui.dart` (cartes, pastilles de choix, interrupteurs, tuiles de chiffres, avatar d’Oupi). Dans l’espace parents, chaque rubrique teinte tout l’écran de sa couleur et s’ouvre sur un bandeau en feutrine où Oupi (et parfois Lala) joue le thème (`assets/images/parent_*.jpg`, Seedream 5.0 Pro) ; à gauche, les couleurs relevées sur l’image prolongent le bandeau sous le titre.

**Règles appliquées** (`lib/domain/rules/viewing_rules.dart`, couvertes par les tests) :
- 1 épisode par jour par défaut (réglable de 1 à 3), compté au lancement.
- L’appli dort de 19 h (réglable de 17 h à 21 h) jusqu’à 7 h, et aussi quand la limite du jour est atteinte. Pendant le dodo, l’enfant n’a plus accès aux menus ; le parent peut réveiller Oupi pour 30 min, 1 h ou 2 h depuis l’espace parents.
- Un épisode abonné ouvre « Oups ! Demande à papa ou maman », puis le contrôle parental, jamais un écran d’achat.
- Aucune lecture automatique : après un épisode, Oupi dort.

## Ce qui est simulé

- **Les épisodes :** seul l’épisode 11, « La Pousse Magique de Noël », a sa vidéo (`assets/videos/ep11_pousse_magique_noel.mp4`, 2 min 26, 1080p, 46 Mo, embarquée dans l’appli). Sans vidéo (`"video": null` dans le catalogue), le lecteur affiche une maquette minutée qui suit la structure du GDD. L’épisode 4 déclenche la vraie pause tactile de son fichier d’interactions (à 2:13). L’espace parents propose une lecture ×10 pour tester vite.
- **Les voix et chansons d’Oupi :** la voix est à venir. Première chanson : « Les couleurs » (Suno, fichier « Quelle est ta couleur », `assets/audio/`), jouée dans le juke-box et pendant la séquence Chanson de la maquette de l’épisode 1. La boucle vidéo de l’accueil existe (`assets/videos/home_bande.mp4`, 10 s, 2208 × 936) ; si l’appareil ne la lit pas, une scène animée dans l’appli prend le relais.

## Abonnement (achats intégrés)

- Sur iPhone et iPad, l’achat passe par l’App Store en StoreKit 2 (`in_app_purchase`) : `lib/infrastructure/store/storekit_app_store.dart`, piloté par `lib/application/subscription_controller.dart`. Abonnements attendus dans App Store Connect : `fr.oupi.oupi.abonnement.mensuel` et `fr.oupi.oupi.abonnement.annuel` (même liste que `APPLE_SUBSCRIPTION_PRODUCT_IDS` côté serveur), dans un même groupe, avec l’essai gratuit de 7 jours.
- Chaque transaction est vérifiée par le serveur (`POST /v1/entitlements/apple`) quand l’appli en a un ; s’il est absent, injoignable ou la refuse, StoreKit fait foi (il ne remonte que des transactions signées par Apple) : un parent qui a payé n’est jamais bloqué. La transaction n’est terminée auprès d’Apple qu’après avoir été enregistrée.
- Au lancement, les abonnements en cours sont redemandés à l’App Store sans mot de passe ; le dernier accès connu est gardé sur l’appareil et reste valable hors ligne jusqu’à sa date de fin.
- L’achat n’est accessible que derrière le contrôle parental. « Restaurer un achat » est dans l’écran d’abonnement et dans l’espace parents.
- Hors iOS (et dans les tests), il n’y a pas de boutique : l’abonnement est simulé en debug seulement.
- Les prix affichés sont ceux de l’App Store ; si la boutique ne répond pas, aucun prix n’est inventé et le bouton reste désactivé.
- Liens obligatoires sous l’écran d’abonnement : conditions d’utilisation (contrat standard d’Apple) et politique de confidentialité, fixée à la compilation avec `--dart-define=OUPI_PRIVACY_URL=https://…` (obligatoire pour publier).
- Bouton « Abo premium test » (espace parents, rubrique Abonnement, et écran d’abonnement) : débloque la version payante sans paiement. Il existe en debug, ou dans un build compilé avec `--dart-define=OUPI_TEST_PREMIUM=true` ; `codemagic.yaml` l’active pour TestFlight (`OUPI_TEST_PREMIUM: "true"`). Passer cette variable à `"false"` avant le build envoyé à la relecture Apple.
- Pour tester un vrai achat : créer les deux abonnements dans App Store Connect, puis acheter avec un compte Sandbox sur un iPhone (build Xcode ou TestFlight).

## Données

- `assets/data/catalog.json` : les 11 épisodes embarqués, utilisés quand l’appli n’a pas de serveur ou pas de réseau.
- Catalogue en ligne : compilée avec `--dart-define=OUPI_API_URL=https://…`, l’appli lit `GET /v1/catalog` sur le serveur Oupi (`backend/`). Sans cette option, elle n’utilise que les épisodes embarqués et ne fait aucune requête réseau.
  - Le dernier catalogue reçu est gardé sur l’appareil et s’affiche tout de suite au lancement ; le serveur est interrogé en arrière-plan (avec ETag) et les nouveautés apparaissent au lancement suivant.
  - Au tout premier lancement, l’appli attend le serveur 4 secondes au plus, puis prend les épisodes embarqués.
  - Un catalogue vide ou illisible ne remplace jamais celui qui marche. Les pauses tactiles reçues sont gardées pour jouer hors ligne.
  - Les vidéos des épisodes abonnés ne sont pas dans le catalogue (route `/playback`, pas encore branchée) : l’appli joue leur maquette.
  - En local : `flutter run --dart-define=OUPI_API_URL=http://localhost:3000` sur le simulateur iPhone, `http://10.0.2.2:3000` sur l’émulateur Android (http autorisé en debug seulement).
- `assets/data/interactions/ep04.json` : pauses tactiles et zones à toucher de l’épisode 4 ; `ep11.json` : celles de l’épisode de Noël (choix de la fête à 1:21, étoile à 1:53).
- Photos du mur des trésors : prises ou choisies par le parent (`image_picker`, 1600 px, qualité 85), copiées dans `documents/souvenirs/` ; seuls les chemins relatifs sont gardés dans les préférences. Elles ne quittent jamais l’appareil et « Réinitialiser » les efface.
- Tout l’état reste sur l’appareil (`shared_preferences`) : aucun compte, aucun SDK de mesure ou de publicité.
- Polices Fredoka et Nunito embarquées (licence SIL OFL, `assets/fonts/`) : aucune requête vers un serveur tiers.

## Prochaines étapes

1. Produire les vidéos des 10 autres épisodes.
2. Créer les abonnements dans App Store Connect et tester un achat Sandbox de bout en bout.
3. Vidéos des épisodes abonnés via `/playback`, et téléchargement des épisodes pour le hors ligne.
4. Voix d’Oupi sur les écrans (« Oups ! Demande à papa ou maman », « Il fait dodo »).
