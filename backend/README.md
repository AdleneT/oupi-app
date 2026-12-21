# Oupi · API

Back-end de l'appli Oupi : catalogue en ligne, pauses tactiles, abonnements App Store et lecture des épisodes abonnés.
NestJS, Prisma et PostgreSQL, en architecture hexagonale.

Aucun compte, aucune donnée sur l'enfant ou le parent. Un abonnement est identifié uniquement par l'`originalTransactionId` d'Apple.

## Démarrer en local

```sh
npm install
cp .env.example .env          # puis remplir ADMIN_API_TOKEN et PLAYBACK_TOKEN_SECRET
npm run db:dev                # Postgres embarqué sur le port 5433 (laisser tourner)
npm run db:migrate            # applique prisma/migrations
npm run db:seed               # importe les 10 épisodes de ../assets/data
npm run apple:certs           # certificats racine Apple dans ./certs
npm run start:dev
```

## Tests

```sh
npm test                      # domaine, cas d'usage, configuration, jetons
npm run test:e2e              # API HTTP complète, adaptateurs en mémoire
TEST_DATABASE_URL=postgresql://oupi:oupi_dev@localhost:5433/oupi_test npm run test:e2e   # + dépôts Postgres
```

Pour les tests Postgres, la base `oupi_test` doit être migrée une fois :
`DATABASE_URL=postgresql://oupi:oupi_dev@localhost:5433/oupi_test npx prisma migrate deploy`.

## Architecture

```
src/
├── domain/                 TypeScript pur : ni Nest, ni Prisma, ni HTTP
│   ├── entities/           Episode, EpisodeInteractions, Entitlement (immuables, validés à la construction)
│   ├── ports/              EpisodeRepository, InteractionsRepository, EntitlementRepository,
│   │                       ProcessedNotificationRepository, AppStoreVerifier, PlaybackTokenIssuer, Clock
│   ├── usecases/           catalogue, administration, achats, notifications App Store, lecture
│   └── errors.ts           erreurs métier, traduites en statuts HTTP par la couche http
├── infrastructure/         adaptateurs des ports
│   ├── prisma/             dépôts Postgres
│   ├── apple/              vérification JWS avec la bibliothèque officielle d'Apple
│   ├── auth/               jetons de lecture HS256 (node:crypto)
│   └── memory/             dépôts en mémoire pour les tests
├── http/                   contrôleurs, DTO (class-validator), garde admin, filtre d'erreurs
├── app/                    module Nest, racine de composition (seul endroit qui branche les adaptateurs)
├── config.ts               lecture et validation de l'environnement
└── main.ts
```

Les dépendances vont dans un seul sens : `http → domain ← infrastructure`, et `app` assemble le tout.
Pour changer de base ou de fournisseur de paiement, on écrit un nouvel adaptateur et on le branche dans `src/app/composition.ts`. Le domaine et les contrôleurs ne bougent pas.

Les règles métier sont dans le domaine, pas dans les DTO. Les DTO ne contrôlent que la forme des données.

## Routes

| Méthode | Route | Accès | Rôle |
|---|---|---|---|
| GET | `/health`, `/health/ready` | public | vivacité, et disponibilité de la base |
| GET | `/v1/catalog` | public | épisodes publiés, même format que `assets/data/catalog.json`, ETag et 304 |
| GET | `/v1/episodes/:id/interactions` | public | pauses tactiles, même format que `assets/data/interactions/ep04.json` |
| GET | `/v1/episodes/:id/playback` | public, `Bearer <playbackToken>` pour un épisode abonné | adresse de la vidéo |
| POST | `/v1/entitlements/apple` | public, 20 requêtes/min | `{ signedTransaction }` (StoreKit 2) → droit et jeton de lecture |
| POST | `/v1/webhooks/app-store` | Apple | notifications serveur App Store v2 |
| GET | `/v1/admin/episodes` | `Bearer <ADMIN_API_TOKEN>` | tous les épisodes, brouillons compris |
| PUT | `/v1/admin/episodes/:id` | admin | crée l'épisode en brouillon (201) ou le remplace (200) |
| PUT | `/v1/admin/episodes/:id/interactions` | admin | remplace les pauses tactiles |
| POST | `/v1/admin/episodes/:id/publish`, `/unpublish` | admin | publication |

Les erreurs ont toutes la même forme : `{ "error": { "code", "message", "details?" } }`.
Codes : 400 forme invalide, 401 jeton admin, 403 `entitlement_required`, 404, 409 `conflict` ou `not_yet_available`, 422 `validation_failed` ou `invalid_purchase`, 429 `rate_limited`, 503 `upstream_unavailable`.

## Règles importantes

- **Vidéos abonnés :** la vidéo d'un épisode abonné n'apparaît jamais dans le catalogue. `/playback` exige un jeton de lecture valide **et** un abonnement encore actif en base, si bien qu'un remboursement coupe l'accès sans attendre l'expiration du jeton.
- **Jeton de lecture :** il vit au plus `PLAYBACK_TOKEN_TTL_SECONDS` et ne dépasse jamais la fin de l'abonnement. L'appli le renouvelle en renvoyant sa transaction au lancement.
- **Notifications Apple :** chaque notification n'est appliquée qu'une fois (journal par `notificationUUID`). Une information plus ancienne que la dernière appliquée est ignorée, car Apple ne garantit pas l'ordre d'arrivée.
- **Pauses tactiles :** une pause doit avoir au moins deux choix, dont au moins une bonne réponse. Elle doit rester dans l'image et avant la fin de l'épisode. Une attente relance toujours la vidéo, pour ne jamais bloquer l'enfant.
- **Base de données :** des contraintes `CHECK` doublent les règles du domaine (format d'identifiant, durée, famille, vidéo en https). Une écriture SQL directe ne peut donc pas créer d'incohérence.

## Migrations

Toute modification du schéma passe par une migration versionnée :

```sh
npm run db:migrate:dev -- --name ajout_de_quelque_chose   # en local, génère prisma/migrations/<date>_<nom>
npm run db:migrate                                        # en production : migrate deploy
```

Ne jamais utiliser `prisma db push`. L'image Docker applique `migrate deploy` à chaque démarrage. C'est sans effet si la base est à jour, et protégé par un verrou si plusieurs instances démarrent en même temps.

## Mise en production

1. Créer une base PostgreSQL et construire l'image (`docker build -t oupi-api .`). Les certificats Apple sont récupérés pendant la construction.
2. Variables d'environnement : `DATABASE_URL`, `ADMIN_API_TOKEN`, `PLAYBACK_TOKEN_SECRET` (deux secrets différents, 32 caractères minimum), `APPLE_ENVIRONMENT=Production`, `APPLE_APP_APPLE_ID` (identifiant numérique de l'app dans App Store Connect) et `APPLE_SUBSCRIPTION_PRODUCT_IDS`.
3. Dans App Store Connect → Oupi → Informations sur l'app → Notifications du serveur App Store, déclarer `https://<domaine>/v1/webhooks/app-store` en version 2, pour la production et pour le bac à sable.
