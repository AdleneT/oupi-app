# Oupi et ses amis — consignes pour Claude

Application Flutter éducative pour les 3–5 ans (architecture hexagonale : `lib/domain`, `lib/application`,
`lib/infrastructure`, `lib/presentation`). Voir `README.md` pour le GDD et le tableau de bord.

## Charte visuelle (à respecter pour TOUT visuel : écrans, maquettes, animations, pages de démo)

Les deux sources de vérité sont le site **https://www.minuitsoixante.fr** et `lib/presentation/theme.dart`.
Ne pas inventer un autre style : on reprend l'univers du site (personnages en feutrine douce, parc pastel,
lumière chaude, contours arrondis) et la palette ci-dessous.

### Palette (`OupiColors`)

| Rôle | Hex | | Rôle | Hex |
|---|---|---|---|---|
| cream (fond) | `#FDF8EF` | | apricot (accent) | `#F59A4F` |
| surface | `#FFFFFF` | | apricotInk | `#B0531A` |
| surface2 | `#FAEFE0` | | apricotSoft | `#FDE6CF` |
| ink (texte) | `#3B2820` | | sage | `#BFC796` |
| muted | `#86695A` | | sageSoft | `#ECEFDA` |
| line | `#EEDFCB` | | sageInk | `#55622F` |
| leaf | `#8BAA48` | | eye | `#235D90` |
| sky | `#DCEEF8` | | eyeSoft | `#DFEAF5` |
| meadow | `#D4E3AE` | | night / nightDeep | `#26305A` / `#141A33` |
| onNight | `#F4EFE6` | | bad | `#BE4329` |

Couleurs des thèmes : couleurs `#E5533D`, formes `#3D7DD8`, chiffres `#D9A010`, émotions `#E2689A`,
routines `#22A094`, lettres `#8A63D2`, corps `#6FA14A`.

### Typographie

- Titres : **Fredoka** (500–700). Texte : **Nunito** (400–800).
- Dans l'app, les polices sont embarquées (`assets/fonts`, licence OFL) : **aucune requête réseau vers un tiers**
  (exigence de la catégorie Kids des stores). Ne pas ajouter de Google Fonts, CDN ou tracker dans l'app.

### Personnages

Chacun porte une petite pousse verte sur la tête et un bloomer en tricot.

| Nom | Animal | Couleurs dominantes | Fiche de référence |
|---|---|---|---|
| **Oupi** | koala | orange abricot, oreilles crème, yeux bleus, bloomer vert sauge | `design/reference/oupi-turnaround.jpg` |
| **Lala** | lapine | crème/blanc cassé, oreilles tombantes roses, yeux marron, bloomer bleu | `design/reference/lala-turnaround.jpg` |
| **Totu** | tortue | vert feuille, plastron crème, yeux ambre, bloomer violet ; lent et posé | `design/reference/totu-turnaround.jpg` |
| **Papi Ibou** | hibou | brun, lunettes dorées, cape verte, pattes orange ; le sage de la bande | `design/reference/papi-ibou-turnaround.jpg` |

Les fiches montrent 4 vues (face, profil gauche, dos, profil droit). Décor de référence :
`design/reference/parc-bande.jpg`.

## Dossier `design/`

- `design/reference/` : images sources fournies par l'équipe (ne pas retoucher).
- `design/atelier-animation/` : fiche technique + banc d'essai des personnages articulés (SVG + GSAP).
  Rig 2D : un groupe `<g>` par os, pivots explicites, deux couches d'animation (idle + action),
  squash & stretch, anticipation, follow-through, parallaxe 5 plans, synchro labiale sur l'audio.
  GSAP est copié dans `vendor/` (pas de CDN). Les voix d'essai (`talk/*.mp3`) viennent d'ElevenLabs.
  C'est une page de travail : elle charge Fredoka/Nunito depuis Google Fonts, ce qui est interdit dans l'app.

## Méthode de travail

- On valide le style graphique avant d'écrire une histoire ou un épisode.
- Branche de travail visuel : `dimitrivisu`.
- Clés d'API (ElevenLabs…) : jamais dans le dépôt ni dans le chat.
