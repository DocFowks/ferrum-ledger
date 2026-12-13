# Clarifications à trancher avant la spec (2026-12-13)

Statut : **validé par Fowks le 2026-12-13 (tout ★)**. Recommandation = ★. Tous les nombres iront dans `prototypes/config/*.lua`.

## 1. Nom et univers

| Option | Nom | Univers visuel | Contrôleur / câble / baie / disque / terminal |
|---|---|---|---|
| ★ A | **Ledger** (« Ferrum Ledger ») | Industriel-comptable, proche du vanilla : acier gris, accents ambre, voyants | Ledger Core / Ledger Line / Cartridge Rack / Ledger Cartridge / Ledger Desk |
| B | **Lattice Vault** | Cristal / matrice : boîtiers sombres, lueur cyan | Lattice Core / Conduit / Shard Bay / Data Shard / Lattice Console |
| C | **Deep Archive** | Pneumatique / archives : tubes cuivre, cylindres | Archive Hub / Pneumatic Tube / Cylinder Rack / Archive Cylinder / Catalogue |

A colle le mieux au style vanilla et s'éloigne nettement du mod Minecraft. Préfixe interne court (ex. `ldg-`). Vérifier l'unicité du nom sur le portail avant de figer (lecture seule, sans publication).

## 2. Stockage des objets

- ★ **Comptes virtuels dans `storage`** : `items[name] = count` par disque, totaux du réseau en cache incrémental. Rapide, capacité libre, pas d'entités cachées. Le disque retiré devient un `item-with-tags` qui porte ses comptes (technique déjà éprouvée sur les reliques de Brood Delve : on déplace la pile, jamais `insert` qui perd les tags).
- Coffres cachés : sûrs mais limités par les emplacements, coûteux à parcourir, et compliqués à rattacher aux disques.

Limite V1 (★) : on refuse les objets qui portent des données (armure avec grille, plans, objets à tags, télécommandes) et les piles entamées (munitions, packs de réparation, objets abîmés). Ils restent dans l'inventaire du joueur, avec un message.

## 3. Câble

- ★ **Entité 1×1 posée en grille** (comme un tuyau, raccords visuels) **et** contact direct entre blocs adjacents. Le réseau est la composante connexe calculée par parcours en largeur (BFS) depuis le contrôleur, recalculée localement quand on pose ou retire un bloc.
- Fil de type circuit : il entre en conflit avec les vrais circuits et il est peu lisible.
- Contact direct seul : compact mais rigide.

## 4. Échelle des disques

Capacité exprimée en **objets** (pas en piles), avec une limite de types. Repère : un coffre en acier contient 4 800 plaques.

| Disque | Objets | Types | Science |
|---|---|---|---|
| ★ T1 | 4 000 | 16 | rouge + verte |
| T2 | 16 000 | 32 | rouge + verte |
| T3 | 64 000 | 64 | + bleue |
| T4 | 256 000 | 128 | + jaune (utilité) |

Baie : 8 disques. Énergie du contrôleur : base + coût par bloc + coût par disque (ordre de grandeur : 100 kW + 5 kW par bloc + 10 kW par disque). Sans énergie, le réseau est figé : lecture seule dans le terminal.

## 5. Arbre technologique (milieu de partie)

| Tech | Prérequis | Débloque |
|---|---|---|
| ★ Stockage en réseau | circuits avancés + science logistique | contrôleur, câble, baie, terminal, disque T1 |
| Flux du réseau | tech 1 + logistique 2 | importeur, exportateur, disque T2 |
| Densité 3 | tech 2 + science chimique (bleue) | disque T3 |
| Densité 4 | tech 3 + science d'utilité | disque T4 |

Le coût s'aligne sur les technologies vanilla de même rang (ex. robotique de construction).

## Questions annexes

- Graphismes V1 : sprites vanilla recolorés en attendant + liste d'assets (specs main/shadow/glow) pour la session assets de Brood Delve. ★ OK ?
- `docs/` versionné dans ce dépôt (Brood Delve le garde local). ★ versionné, puisqu'il n'y a pas de remote.
