# Ferrum Ledger — liste des assets à produire

Pour la session « assets » (workflow Nano Banana et grade vers le style vanilla, `tools/assets/**` de Brood Delve).

**Prompts prêts** : [prompts/assets-nano-banana/2026-12-13-ferrum-ledger.md](prompts/assets-nano-banana/2026-12-13-ferrum-ledger.md) (10 planches, références dans `asset-refs/`).

**Animations** : seul le noyau anime son sprite (EEI). La baie, le pupitre et les IO ont un corps statique et une surcouche de lumière animée (`rendering.draw_animation`), jouée quand le réseau est en ligne.

**En attendant** : des sprites vanilla recolorés en ambre (`prototypes/retint.lua`).

**Direction artistique** : industriel-comptable. Acier gris brossé, rivets, plaques gravées, accents ambre (`#FFB840`) et voyants. Aucune ressemblance avec le mod Minecraft d'origine : pas de blocs cubiques ni de palette bleu-gris de type « disque dur ».

**Conventions de format** (identiques à Brood Delve, Factorio 2.1) :
- les PNG en haute résolution ont `scale = 0.5` ;
- chaque calque a sa fiche `util.sprite_load` (`.lua` à côté, avec width, height, shift, line_length) ;
- l'ombre est un calque séparé avec `draw_as_shadow` ;
- la lueur est un calque séparé avec `draw_as_glow` ou `draw_as_light` ;
- les icônes font 64 px avec mipmaps : 120×64 contient les tailles 64, 32, 16 et 8.

## Entités

Les dimensions des calques sont en pixels haute résolution.

| Asset | Tuiles | main | shadow | glow / light | Remarques |
|---|---|---|---|---|---|
| `ldg-core` | 2×2 | ~160×180 | ~200×120 | voyants ambre, animation lente de 8 images en boucle | coffre-fort à registre avec des cadrans ; montrer l'état (idle / actif) avec 2 variantes de glow |
| `ldg-line` | 1×1 | 64×64 × 16 variantes | 64×64 × 16 | — | gaine d'acier à rainure ambre. Les 16 formes suivent `prototypes/config/line_shapes.lua` : single, 4 bouts, 2 droites, 4 coins, 4 T, croix. Rendu au niveau du sol (`floor-mechanics`) |
| `ldg-rack` | 1×1 | ~66×76 | ~90×50 | 8 petits voyants (1 par emplacement) | baie à tiroirs ; les tiroirs pleins peuvent passer en overlay plus tard (M4+) |
| `ldg-desk` | 1×1 | ~70×90 | ~100×50 | écran ambre (light) | pupitre incliné, écran et clavier |
| `ldg-importer` | 1×1, sans direction | ~64×80 | ~90×50 | voyants verts, surcouche animée 4 images | entonnoir à rouleaux ; la flèche de cible est dessinée par script |
| `ldg-exporter` | 1×1, sans direction | ~64×80 | ~90×50 | voyant rouge-orangé, surcouche animée 4 images | dôme à buse et piston |
| remnants | 1×1 et 2×2 | ~100×100 | — | — | débris d'acier ; en attendant, `small-remnants` et `medium-remnants` |

## Icônes (64 px avec mipmaps)

| Icône | Contenu |
|---|---|
| `ldg-core`, `ldg-line`, `ldg-rack`, `ldg-desk` | vue 3/4 simplifiée de l'entité |
| `ldg-cartridge-t1` … `t4` | même cartouche ; une étiquette de couleur par tier (cuivre, bleu acier, rouge, violet, comme les teintes de `config/cartridges.lua`) et 1 à 4 encoches |
| technologies (256 px) : `ldg-ledger-networks`, `ldg-ledger-flow`, `ldg-dense-cartridges`, `ldg-vast-cartridges` | registre ouvert relié à des baies ; cartouches empilées (dense) ; mur de cartouches (vast) |
| groupe d'objets (128 px, facultatif) | sceau « FL » ambre sur l'acier |

## Sons (facultatif, procédural comme Brood Delve 1.0.1)

- Insertion de cartouche : clic métallique.
- Retrait de cartouche : glissement.
- Ouverture du pupitre : ronronnement court.
- Réseau hors ligne : bip grave.

## Intégration

- Les fichiers vont sous `mod/ferrum-ledger/graphics/{entity,icons,technology}/`.
- Il faut ensuite remplacer `Retint.copy(...)` et `Retint.icon(...)` dans `prototypes/entities/blocks.lua` et `prototypes/items/cartridges.lua`.
- Vérifier avec un client fenêtré : le serveur headless ne charge pas les sprites.
