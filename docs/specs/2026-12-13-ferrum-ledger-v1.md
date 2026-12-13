# Spec V1 — Ferrum Ledger (Factorio 2.1.25, jeu de base seul)

Décisions validées par Fowks le 2026-12-13 (voir `2026-12-13-clarifications.md`). Toutes les valeurs chiffrées sont dans `prototypes/config/*.lua` ; celles d'ici sont les valeurs par défaut.

## 1. Identité

- id `ferrum-ledger`, titre « Ferrum Ledger », préfixe des prototypes `ldg-`.
- Univers : industriel-comptable, acier gris et accents ambre. Graphismes V1 : sprites vanilla recolorés ; liste d'assets dans `docs/assets.md`.

## 2. Blocs

Un **bloc** est une entité du réseau. Deux blocs sont **reliés** si une tuile de l'un touche une tuile de l'autre par un côté (pas en diagonale). Un réseau est une composante connexe de blocs sur une même surface.

| Bloc | Prototype | Taille | Rôle |
|---|---|---|---|
| Ledger Core | `ldg-core` (`electric-energy-interface`) | 2×2 | cœur, consomme l'énergie |
| Ledger Line | `ldg-line` (`simple-entity-with-owner`) | 1×1 | câble |
| Cartridge Rack | `ldg-rack` (`container`, 8 emplacements) | 1×1 (taille du coffre vanilla repris en attendant l’art) | accueille les cartouches |
| Ledger Desk | `ldg-desk` (`simple-entity-with-owner`) | 1×1 | terminal |
| Importer / Exporter (M3) | `ldg-importer`, `ldg-exporter` | 1×1 | orientés vers une entité voisine |

**État d'un réseau**

- `online` : un seul cœur dans la composante, et ce cœur est alimenté.
- `unpowered` : un seul cœur, mais sans énergie. Le terminal reste en lecture seule.
- `no_core` : aucun cœur. Le terminal affiche « pas de cœur ».
- `conflict` : au moins 2 cœurs. Le réseau est inactif et l'interface affiche un avertissement.

**Énergie.** La consommation du cœur vaut `base + par_bloc × blocs + par_cartouche × cartouches`. Valeurs par défaut : 100 kW, 5 kW et 10 kW. Le prototype est un `electric-energy-interface` (`power_usage` et `electric_buffer_size` sont modifiables en jeu). Le cœur est alimenté si `energy ≥ power_usage` (au moins un tick de réserve).

## 3. Cartouches (disques)

| Objet | Objets max | Types max |
|---|---|---|
| `ldg-cartridge-t1` | 4 000 | 16 |
| `ldg-cartridge-t2` | 16 000 | 32 |
| `ldg-cartridge-t3` | 64 000 | 64 |
| `ldg-cartridge-t4` | 256 000 | 128 |

- Type `item-with-tags`, pile de 1.
- Le contenu vit dans `storage.cartridges[id] = { tier, items = {[name] = count}, total, types }`. L'objet ne porte que l'étiquette `ldg_id` : son contenu suit l'objet partout (inventaire, sol, robot), sans copie.
- Une cartouche sans `ldg_id` est vide. Elle reçoit un identifiant la première fois qu'une baie la voit.
- La description (`custom_description`) affiche le remplissage. Elle est mise à jour quand la baie est ouverte ou rescannée.
- Si deux objets portent le même identifiant (triche ou éditeur), seul le premier vu compte.

**Ce que le réseau accepte** : une pile est refusée si au moins une condition est vraie.
- Son type de prototype figure dans `config.rejected_types` : armure, plans, outils de sélection, `item-with-*`, télécommandes…
- Elle porte des données (`stack.item ~= nil`).
- Sa qualité n'est pas `normal`.
- Elle est entamée : santé < 1, munitions < chargeur plein ou durabilité < maximum.

Une pile refusée reste où elle est, et le joueur reçoit un message localisé.

## 4. Comptabilité (logique pure, `scripts/logic/ledger.lua`)

**Insertion d'un nom × n.**
1. Remplir d'abord les cartouches qui contiennent déjà ce nom, dans l'ordre stable des cartouches du réseau.
2. Puis les cartouches qui ont encore un type libre.
3. S'arrêter à la limite d'objets de chaque cartouche.

La fonction renvoie le nombre inséré. Le reste ne quitte jamais sa source.

**Retrait.** Il commence par la cartouche qui en contient le moins, pour libérer des types. La fonction renvoie le nombre retiré.

**Cache.** Les totaux du réseau (`net.items[name]`, `used`, `capacity`) sont tenus à jour à chaque opération. Ils sont recalculés entièrement seulement quand la liste des cartouches change.

**Garde-fous.**
- Le retrait vers le joueur se fait d'abord par `insert`. Seule la quantité réellement insérée est retirée du réseau.
- Pour l'insertion depuis le curseur, seule la quantité acceptée est retirée de la pile.

## 5. Graphe (logique pure, `scripts/logic/graph.lua`)

- **Index** : `tiles[surface]["x,y"] = bloc`.
- **Pose d'un bloc** : on cherche ses voisins. Sans voisin, il forme un nouveau réseau. Sinon, il rejoint ou fusionne les réseaux voisins, et le plus grand réseau garde son identifiant.
- **Retrait d'un bloc** : parcours en largeur (BFS) depuis chaque voisin. Si le réseau est scindé, chaque partie reçoit un réseau ; la plus grande garde l'identifiant. Les cartouches suivent leur baie, si bien qu'aucun objet n'est perdu.
- **Coût** : proportionnel à la taille de la composante touchée, et seulement lors d'une pose ou d'un retrait.

## 6. Événements et robustesse

- **Pose** : `on_built_entity`, `on_robot_built_entity`, `script_raised_built` et `script_raised_revive`, filtrés sur les blocs.
- **Retrait** : `on_player_mined_entity`, `on_robot_mined_entity`, `on_entity_died` et `script_raised_destroy`.
- **Baie détruite** : ses cartouches vont dans `loot`, donc au sol.
- **Baie minée** : le moteur rend son contenu au mineur.
- **Scan d'une baie** (8 emplacements, ajout ou retrait de cartouches), à chaque :
  - fermeture de son interface (`on_gui_closed`) ;
  - pose ou retrait de la baie ;
  - passage d'un scan tournant (`scan_period` ticks, quelques baies par passage).
- **Cartouche hors de la baie** : ses données restent en `storage`, donc aucune perte. Elle sort du réseau au scan suivant.
- **Terminal ouvert pendant un changement** : chaque réseau a une `revision`. Les terminaux ouverts se rafraîchissent au plus une fois par `gui_refresh_period` ticks quand la révision change. L'ensemble à rafraîchir vit dans `storage`.
- **Sauvegarde et ajout à une partie existante** : migrations `storage` versionnées. `on_configuration_changed` relance le scan de toutes les surfaces à la recherche des blocs.

## 7. Terminal (Ledger Desk)

**Ouverture.** Une `custom-input` reliée à `open-gui` ouvre le terminal quand `player.selected` est un `ldg-desk` à portée. L'état de l'interface est rangé par joueur dans `storage.players[i]`.

**Interface.**
- En-tête : état du réseau, objets utilisés / capacité, types utilisés / capacité.
- Champ de recherche :
  - M1 : sur le nom interne ;
  - M2 : sur le nom traduit, via `request_translation`, dont le résultat arrive dans un événement déterministe.
- Tri : par nom ou par quantité, en ordre croissant ou décroissant.
- Grille de `sprite-button` d'objets avec leur quantité.

**Clics sur la grille.**

| Clic | Effet |
|---|---|
| gauche | retire une pile |
| droit | retire une demi-pile |
| Maj + gauche | retire tout ce qui tient dans l'inventaire |
| Ctrl + gauche | retire 1 objet |
| n'importe quel clic, avec une pile au curseur | dépose la pile du curseur |

**Bouton « Déposer l'inventaire »** (M2) : il dépose toutes les piles acceptées de l'inventaire principal, sauf les emplacements filtrés.

**Hors ligne.** Si le réseau n'est pas `online`, la grille reste affichée en lecture seule et les retraits et dépôts sont refusés avec un message.

## 8. Recettes et technologies

| Tech | Coût | Prérequis | Débloque |
|---|---|---|---|
| `ldg-ledger-networks` | 250 × (rouge + verte), 30 s | `advanced-circuit` | core, line, rack, desk, cartouche T1 |
| `ldg-ledger-flow` (M3) | 300 × (rouge + verte), 30 s | ledger-networks, `logistics-2` | importer, exporter, cartouche T2 |
| `ldg-dense-cartridges` | 300 × (rouge + verte + bleue), 30 s | ledger-flow, `chemical-science-pack` | cartouche T3 |
| `ldg-vast-cartridges` | 500 × (rouge + verte + bleue + jaune), 45 s | dense-cartridges, `utility-science-pack` | cartouche T4 |

Les noms de techno n'ont pas de suffixe numérique (Factorio le lirait comme un niveau).

**Recettes par défaut** (dans `prototypes/config/recipes.lua`) :

| Objet | Ingrédients |
|---|---|
| core | 20 acier, 10 circuits avancés, 20 circuits électroniques |
| line ×2 | 1 plaque de fer, 2 câbles de cuivre |
| rack | 10 acier, 10 circuits électroniques, 1 coffre en acier |
| desk | 5 acier, 10 circuits électroniques, 5 circuits avancés |
| T1 | 2 circuits avancés, 4 plastiques, 2 acier |
| T2 | 8 circuits avancés, 8 plastiques, 4 acier |
| T3 | 4 unités de traitement, 8 plastiques, 4 acier |
| T4 | 16 unités de traitement, 4 structures basse densité |

## 9. Importeur et exportateur (M3)

> Réalisé (2026-12-13) : les blocs ne pivotent pas. La cible est l'entité voisine qui a un inventaire, sur le côté choisi (N, E, S, O), avec un bouton « Cible suivante ». Une flèche ambre (`orientation_target`) montre la cible. Le panneau de réglage n'est pas relatif : il s'ouvre au clic, comme le pupitre. Exportateur : une quantité vide signifie « pousser ».

Chaque bloc est orienté vers une entité voisine qui a un inventaire. Il porte un filtre de 5 objets maximum, réglé dans une interface relative.
- **Importeur** : il aspire vers le réseau les objets filtrés. Sans filtre, il aspire tout ce qui est accepté.
- **Exportateur** : il maintient dans la cible une quantité par objet filtré.

Le travail se fait par lots (`batch_size`) et se répartit sur les ticks (file tournante, `ops_per_tick`). Seuls les réseaux `online` travaillent.

## 10. Multijoueur, performance, preuves

- **Multijoueur.** Tout l'état vit dans `storage` et ne change que dans des événements. Rien n'est écrit dans `on_load`, et aucune logique ne dépend de la langue.
- **Scénarios client.** Chacun force un CRC et contrôle l'absence de désync (`MP_FAILS`).
- **Performance.**
  - Objectif : moins de 0,3 ms par tick (`scriptUpdate`) pour un réseau de 200 blocs, 64 cartouches et 50 importeurs/exportateurs (scénario `perf`, M4).
  - Pas de travail par tick quand rien ne change.
- **Tests.**
  - Logique pure : `graph`, `ledger`, `accept`, `view` et `power`.
  - Selftest au chargement.
  - Scénarios RCON `m1`, `m3`, `perf` et `mp`, avec captures du terminal.
