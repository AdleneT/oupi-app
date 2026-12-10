# Fabrication des marionnettes et du décor

Ces scripts produisent les couches de `../pup/` et `../park/` à partir des images de `design/reference/`.
Aucun pixel des personnages n'est redessiné : on découpe et on ne comble que ce qui était caché.

Dépendances : `pip install rembg opencv-contrib-python-headless pillow numpy`.
Lancer depuis un dossier de travail (ici `_travail`, à ne pas commiter) :

| Étape | Script | Résultat |
|---|---|---|
| 1 | `python3 1_decoupe_fiches.py _travail` | les 4 vues de chaque fiche, détourées (`_travail/src/`) |
| 2 | `python3 2_couches_personnages.py _travail/out _travail` | couches articulées + `rig.json` (pivots, ordre) |
| 3 | `python3 3_verifier_poses.py _travail/out _travail` | planche de contrôle `check.jpg` et écart pose de repos / fiche |
| 4 | `python3 4_masques_parc.py _travail` | masques des personnages d'origine dans le parc |
| 5 | `python3 5_parc_sans_personnages.py _travail` | parc sans personnages (zones comblées) |
| 6 | `python3 6_plans_parallaxe.py _travail/park/clean.png _travail/L` | fond, nuages, papillons, premier plan + `park.json` |
| 7 | `python3 7_assembler_page.py _travail/out _travail/L` | `../index.html` (données du rig intégrées) |

Puis copier `_travail/out/*.webp` dans `../pup/` et `_travail/L/*.webp` dans `../park/`.

Réglages par personnage (pivots, cou, hanches, yeux, bouche) : dictionnaires `FRONT` et `PROFILE`
en tête de `2_couches_personnages.py`, en pixels de la vue découpée. Placement dans le parc : `CAST` dans `page.html`.

## Limites connues

- Les zones du parc où se trouvaient les personnages d'origine sont comblées automatiquement : c'est flou de près.
  Les marionnettes sont placées exactement sur ces zones, donc on ne les voit que pendant les déplacements.
  Un parc vide généré avec le même outil que la référence les supprimerait.
- Paupières et visage sous la bouche : reconstitués avec la fourrure voisine (pas d'expression dessinée dans les fiches).
- Papi Ibou n'a pas d'aile articulée : sur la fiche ses ailes sont sous la cape.
