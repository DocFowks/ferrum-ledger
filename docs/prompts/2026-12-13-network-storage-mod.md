# Prompt — Mod Factorio de stockage en réseau (inspiré de Refined Storage)

## Rôle et objectif

Tu conçois et développes un mod pour **Factorio 2.1.25** (jeu de base seul, sans Space Age ni Quality), dans le dossier
`C:\Users\Fowks\Claude Code\Mod Factorio Stockage en réseau`. Le mod est **inspiré** du principe du mod Minecraft
« Refined Storage » : un réseau de stockage centralisé où les objets sont rangés sous forme de comptes (pas d'emplacements
de coffre). Le joueur les consulte, les insère et les retire depuis un terminal unique avec recherche. Plus tard, le réseau
importe, exporte et fabrique automatiquement.

C'est une **œuvre originale** :
- noms, textes, graphismes et sons propres au mod ;
- aucune reprise du nom « Refined Storage », de ses noms d'objets, de ses textures ou de son interface ;
- seul le principe de jeu est repris.

## Ancrages (existants à réutiliser, chemins réels)

- **Jeu** : `C:\Program Files (x86)\Steam\steamapps\common\Factorio`, installation Steam.
  - Doc API locale : `<Factorio>/doc-html/runtime-api.json` et `prototype-api.json`. Vérifier chaque API dans ces fichiers avant de l'utiliser.
  - Données utilisateur : `%APPDATA%\Factorio\mods`.
- **Projet de référence du même auteur** : `C:\Users\Fowks\Claude Code\Mod Factorio RPG avec donjons`, mod « Brood Delve » (dépôt `DocFowks/brood-delve`). Outils et méthodes éprouvés à **copier et adapter**, pas à réécrire :
  - `tools/run_tests.py` : tests Lua purs (lupa, Lua 5.2) dans une venv `.dev/venv` ;
  - `tools/factorio_check.py` : chargement headless, selftest en jeu, isolation via `.dev/write-data` et une junction `.dev/mods` ;
  - `tools/factorio_rcon.py` : scénarios serveur dédié + RCON, client fenêtré, captures, contrôle multijoueur `MP_FAILS` et `mp-probe` ;
  - `tools/package_mod.py` : zip du mod ;
  - dans ce même projet : `installer/`, `tools/build_installer.py`, `tools/build_site.py`, `site/` et `.github/workflows/`, pour la release et le site plus tard ;
  - pièges déjà connus : `.claude/memory/NOTES.md` et la mémoire projet de Claude Code ;
  - conventions : `scripts/core/events.lua` (dispatcher unique), `scripts/core/migrations.lua` (storage versionné, append-only), `prototypes/config/*.lua` (aucune valeur en dur dans la logique).
- Graphismes : une session « assets » existe dans le projet Brood Delve (`tools/assets/**`, workflow Nano Banana, grade vers le style vanilla). Ne génère pas d'images toi-même. Rédige une liste d'assets avec leurs specs (taille, couches main/shadow/glow), et utilise des sprites vanilla recolorés en attendant.

## Périmètre

**V1 (cœur jouable)**
1. **Contrôleur** : le cœur du réseau, une entité alimentée en électricité. Un seul par réseau, avec une consommation proportionnelle au réseau.
2. **Câble réseau** : il relie les blocs entre eux. Un réseau = la composante connexe des blocs reliés au contrôleur.
3. **Baie de disques** : elle accueille des **disques de stockage** de plusieurs tailles (capacité en nombre d'objets et en types différents). Le contenu reste dans le disque quand on le retire : il devient un objet qui porte ses données.
4. **Terminal** : une interface de grille avec recherche texte, tri (nom, quantité) et filtre. On y insère par clic ou glisser, et on retire 1, une pile, une demi-pile ou tout. Il affiche les quantités et la capacité utilisée.
5. **Importeur et exporteur** : ils sont posés sur une entité adjacente (coffre, machine). L'importeur aspire les objets filtrés vers le réseau, l'exporteur pousse ou maintient un stock filtré.
6. **Recettes et technologies** : une progression cohérente avec le jeu de base (milieu de partie).

**V2 (après validation de la V1)**
- Terminal de fabrication ;
- autofabrication : motifs (recette enregistrée) et fabricants (assembleurs reliés) ;
- signaux de circuit (quantités du réseau lues sur un combinateur) ;
- stockage des fluides ;
- accès sans fil.

**Hors périmètre** : Space Age, Quality, tout ce qui demande une modification de l'exécutable.

## Règles techniques (non négociables)

- **Multijoueur sans friction** :
  - Factorio est en lockstep déterministe. Tout l'état du mod vit dans `storage` et ne change que dans des événements.
  - Interdits : écrire dans `on_load` ; tout état de module mutable hors `storage` ; toute logique qui dépend de la langue, de l'écran ou d'un joueur local.
  - Les GUI sont par joueur, mais le contenu du réseau est partagé et cohérent pour tous.
  - Chaque scénario client vérifie l'absence de désync (CRC forcé, journaux, client toujours connecté).
- **Performance** :
  - Les comptes d'objets sont dans des tables indexées par nom, avec mise à jour incrémentale.
  - Importeurs et exporteurs travaillent par lots, répartis sur plusieurs ticks. Viser moins de 0,3 ms par tick avec un gros réseau (scénario `perf` à écrire).
- **Robustesse** :
  - Une entité retirée, minée ou détruite ne doit jamais faire perdre d'objets : le disque rend ses objets, et un réseau scindé recalcule ses composantes.
  - Prévoir les cas limites : réseau plein, contrôleur sans énergie, disque retiré pendant qu'un terminal est ouvert, sauvegarde et rechargement, ajout du mod à une partie existante.
- **Fichiers** : le dossier du mod reste en fins de ligne LF (`.gitattributes` : `mod/** text=auto eol=lf`). En multijoueur, Factorio compare l'empreinte des fichiers du mod.
- **Pas de `require` à l'intérieur des fonctions.** Python qui lit des fichiers non sûrs : `-I`. Ne lancer qu'un seul Factorio de test à la fois, et vérifier qu'il ne reste aucun processus `factorio` après chaque run.

## Méthode (Fowks)

**Clarify → Spec → Plan → TDD → Implement → Verify → Remember.**

1. **Clarifier d'abord.** Présenter à Fowks, en français, des propositions concrètes et attendre sa validation avant tout code. Points à trancher :
   - le nom du mod et son univers (thème visuel) ;
   - le stockage des objets : comptes virtuels dans `storage`, ou vrais coffres cachés ;
   - le câble : entité posée en grille, ou fil type circuit, ou contact direct entre blocs ;
   - l'échelle des disques (capacités) ;
   - le placement dans l'arbre technologique.
2. **Spec** dans `docs/specs/`, puis **plan** de jalons (V1 découpée en M1, M2, etc.).
3. **TDD** :
   - logique pure (comptes, capacités, composantes du réseau, filtres) testée hors jeu ;
   - selftest au chargement ;
   - scénarios RCON en jeu, avec captures du terminal.
4. **Preuve avant « fini »** : tests, `factorio_check` et scénarios exécutés après la dernière modification, avec captures regardées.
5. **Mémoire projet** :
   - `.claude/memory/STATE.md` (< 3 Ko, présent seulement) ;
   - pièges dans `.claude/memory/NOTES.md`.

## Livrables de la première session

- Ce dossier initialisé :
  - `mod/<nom-du-mod>/` avec `info.json`, `data.lua` et `control.lua` minimaux ;
  - `tests/`, `tools/` (adaptés de Brood Delve), `.dev/` (local, ignoré) ;
  - `.gitignore`, `.gitattributes` ;
  - `git init` (pas de dépôt distant sans accord).
- Les propositions de clarification présentées à Fowks. Le code de gameplay attend sa validation.
- Une fois validé : la spec, le plan, et le jalon M1 (contrôleur + câble + baie de disques + terminal minimal), vérifié en jeu.

## Anti-patterns

- Recréer l'apparence, les noms ou l'interface du mod Minecraft.
- Inventer une API Factorio sans la vérifier dans `runtime-api.json` ou `prototype-api.json`.
- Mettre des valeurs en dur dans la logique au lieu de `prototypes/config`.
- Annoncer « ça marche » sans run.
- Lancer deux Factorio de test en parallèle.
- Publier quoi que ce soit (GitHub, mod portal) sans l'accord explicite de Fowks.

Réponses à Fowks : français, courtes et factuelles ; code et identifiants en anglais.
