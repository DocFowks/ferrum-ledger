# Prompts Nano Banana — assets de Ferrum Ledger

**10 planches** couvrent tous les assets de [docs/assets.md](../../assets.md) : 6 entités (dont 5 animées), les liaisons, les débris, 6 icônes de bâtiment, 4 cartouches, 4 technologies et le groupe d'objets. Une planche est une seule image qui contient plusieurs assets ou plusieurs images d'animation, ce qui garantit le même style et réduit le nombre de générations. Les sons sont hors de ce document.

## 1. Références à joindre

Les références se régénèrent avec deux commandes. Le dossier `asset-refs/` est ignoré par git, car il contient des graphismes de Wube.
```powershell
.dev/venv/Scripts/python -I tools/factorio_rcon.py refs
```
```powershell
.dev/venv/Scripts/python -I tools/assets/icon_refs.py
```

| Fichier | Ce qu'il montre | À joindre pour |
|---|---|---|
| `asset-refs/screens/ref-07-vanilla-closeup.png` | coffres, combinateur, bras, assembleur et roboport vanilla en gros plan : **l'ancre de style** | toutes les planches d'entités |
| `asset-refs/screens/ref-02-vanilla-row.png` | ligne vanilla de même empreinte (accumulateur 2×2, coffres 1×1) | toutes les planches d'entités (échelle) |
| `asset-refs/screens/ref-01-ledger-row.png` | les blocs actuels (provisoires) : noyau, liaison, baie, pupitre, importeur (vert), exportateur (rouge) | toutes les planches d'entités (empreinte et place de chaque bloc) |
| `asset-refs/screens/ref-03-core.png`, `ref-04-rack-desk.png`, `ref-05-importer-exporter.png` | gros plans des blocs actuels | la planche du bloc concerné |
| `asset-refs/screens/ref-06-line-shapes.png` | les formes de liaison actuelles : croix, T, coude, droites, isolée | S05 |
| `asset-refs/screens/ref-08-night.png` | rendu de nuit : lampe et machines éclairées | planches animées (intensité des lueurs) |
| `asset-refs/icons/icons-buildings.png`, `icons-items.png` | icônes vanilla en ×2 | S07, S08, S10 |
| `asset-refs/icons/tech.png` | icônes de technologies vanilla | S09 |

Dans la conversation Gemini, joindre au premier message `ref-07`, `ref-02` et `ref-01`. Joindre les autres au moment de la planche qui les cite, avec `next` (par exemple « next, voici la référence du coude »).

## 2. Comment les animations sont faites

- **Un seul type d'entité anime son sprite** : le noyau, qui est un `electric-energy-interface` avec `animation`.
- **Les autres blocs ont un corps statique** : baie et importeur/exportateur (`container`), pupitre (type `constant-combinator`). Leur animation est une **surcouche de lumière** jouée par script (`rendering.draw_animation`, comme la flèche des IO), seulement quand le réseau est en ligne.
- C'est pourquoi chaque planche animée demande **le même objet, immobile et identique, image après image**. Seuls changent les voyants, les écrans et quelques petites pièces mobiles.
- L'outil de découpe garde l'image 1 comme corps. Pour chaque image, il extrait la couche de lueur : les pixels clairs et saturés qui diffèrent de l'image 1.
  - Si le corps dérive un peu d'une image à l'autre, ce n'est pas grave : seule la lueur est reprise.
  - Si les lumières ne changent pas, la planche est à refaire.
- **Les liaisons ne sont pas animées.** Ce sont 16 variantes posées au sol, et une animation coûterait 16 surcouches de plus. Une pulsation le long des gaines est une idée pour plus tard.
- **Ordre de lecture des images** : de gauche à droite, puis de haut en bas. La dernière image doit revenir sans à-coup sur la première, car c'est une boucle.

## 3. Formats attendus après découpe (rappel de docs/assets.md)

- **Taille** : 64 px HR par tuile, déclarés avec `scale = 0.5`.
- **Calques** : l'ombre et la lueur sont des calques séparés, que l'outil calcule. Il ne faut donc **jamais d'ombre portée sur le fond**.
- **Icônes** : 64 px avec mipmaps. Les technologies font 256 px.
- **Teintes des cartouches** :

  | Cartouche | Étiquette | Code |
  |---|---|---|
  | T1 | cuivre | `#D9A659` |
  | T2 | bleu acier | `#73BFF2` |
  | T3 | rouge | `#F27359` |
  | T4 | violet | `#BF80F2` |

## 4. Prompt maître (copier tout le bloc, avec ref-07, ref-02 et ref-01 jointes)

```text
You are my asset artist for a Factorio 2.1 mod called "Ferrum Ledger": a networked item-storage system built from
industrial bookkeeping machines. You will generate a numbered series of images, ONE image per message, in the order
of the list below.

Art direction for the whole series:
- Exactly the rendering style of the attached Factorio screenshots: realistic, painted, slightly gritty industrial
  metal; worn brushed grey steel, rivets, bolted plates, dark recesses, small cables; muted colours.
- Accent colour: warm amber (#FFB840) for lamps, gauges, engraved grooves and trims. Indicator lights are small and
  sharp; when lit they are bright and saturated, everything else stays muted and desaturated.
- The theme is a ledger / registry: counters, dials, drawers, index tabs, punched slots, a little like a bank vault
  crossed with a telegraph office. Never cubic blocks, never a blue-grey "hard drive" look, no screens with readable
  text.
- Camera: Factorio's top-down view, orthographic, looking down at about 45 degrees: the ground footprint reads almost
  square and the vertical parts rise toward the top of the image. Sun light from the top-left, same light as the
  screenshots.
- Scale: one ground tile is about one metre; the attached screenshots show 1x1 chests and a 2x2 accumulator: match
  their size and level of detail exactly.

Rules for every image:
- Follow the sheet text exactly: grid size, aspect ratio, cell order, background colour.
- The background must be a perfectly flat pure colour (the chroma key given per sheet) so I can cut the assets out:
  no gradient, no floor, no ground tiles, no cast shadow on the background, no grid lines, no labels.
- Animation sheets: every cell shows the SAME object, at the same position, size, angle and lighting, pixel-aligned
  from cell to cell, like consecutive frames of one looping game animation. Only the details listed for the sheet
  change between frames. Frames are read left to right, then top to bottom; the last frame loops smoothly back to
  the first.
- Never write text, numbers or letters inside the images. No logo, no watermark.
- Keep one consistent art direction across the whole series (match the attached screenshots and the images you
  already made in this conversation).
- Generate ONLY sheet S01 now. After each image, stop and wait. When I write "next", generate the next sheet. When I
  write "redo Sxx: <remark>", regenerate that sheet taking the remark into account, then wait again.

THE LIST:

[S01] Ledger Core, animated, 8 frames. ONE image, aspect ratio 2:1, highest resolution available.
Layout: strict grid of 4 columns x 2 rows, 8 cells, one frame per cell. Background: perfectly flat pure magenta
(#FF00FF) everywhere, including between cells. The object is centered in its cell, fills about 70% of it, never
touches the cell border.
Object: the heart of the storage network, a 2x2-tile machine (same footprint as the accumulator in the screenshot,
a bit taller): a squat armoured vault of grey steel on a riveted base frame, with a round brass-rimmed counting
dial on its front-top face, two small drum counters, a row of six small amber indicator lamps along the top edge,
and thick cable glands on the sides where the network ducts plug in.
Animation (working loop): the dial needle sweeps one full turn over the 8 frames (45 degrees per frame); the six
amber lamps light in a chasing pattern, one step per frame; a soft amber glow breathes in the dial window (dim in
frames 1 and 8, brightest in frames 4-5). The steel body does not move.

[S02] Cartridge Rack, animated, 4 frames. ONE image, aspect ratio 1:1, highest resolution available.
Layout: strict grid of 2 columns x 2 rows, 4 cells, one frame per cell. Background: perfectly flat pure magenta
(#FF00FF). Object centered, about 65% of the cell, never touching the border.
Object: a 1x1-tile steel filing cabinet (same footprint and height as the steel chest in the screenshot) holding 8
narrow horizontal drawers in two columns of four, each drawer with a small brass index tab and one tiny status
lamp; reinforced corners, a hinged top lid with rivets.
Animation (reading activity): the 8 drawer lamps blink in a scanning pattern, amber, 2 or 3 lamps lit per frame, a
different combination each frame; everything else identical.

[S03] Ledger Desk, animated, 4 frames. ONE image, aspect ratio 1:1, highest resolution available.
Layout: strict grid of 2 columns x 2 rows, 4 cells, one frame per cell. Background: perfectly flat pure magenta
(#FF00FF). Object centered, about 65% of the cell, never touching the border.
Object: a 1x1-tile operator desk (footprint of the constant combinator in the screenshot, slightly taller): a small
sloped steel console on a pedestal, a recessed amber monochrome screen on the slanted face, a brass keyboard
of chunky keys below it, a paper-roll holder on one side.
Animation (terminal idle): the screen shows abstract glowing amber bars and dots (NOT letters or numbers) that
scroll up by one line per frame; one keyboard lamp blinks on frames 1 and 3. Body identical in every frame.

[S04] Importer and Exporter, animated, 4 frames each. ONE image, aspect ratio 2:1, highest resolution available.
Layout: strict grid of 4 columns x 2 rows, 8 cells. Row 1 = Importer frames 1-4, row 2 = Exporter frames 1-4.
Background: perfectly flat pure magenta (#FF00FF). Object centered, about 65% of the cell, never touching the border.
Both objects: 1x1 tile (same footprint as the iron chest in the screenshot), a compact steel housing that sits
against a neighbouring chest; they do NOT point in a direction (the game draws a separate arrow), so keep them
symmetrical seen from above.
- Importer: a wide funnel-shaped intake on top with a slatted grille and two counter-rotating roller drums inside;
  accent lamps green (#5BE36B) with amber trims. Animation: the rollers turn (stripes shift one quarter per frame),
  the green lamp ring brightens in sequence around the funnel.
- Exporter: a domed top with a central pusher nozzle and a small piston beside it; accent lamps orange-red
  (#FF6A3D) with amber trims. Animation: the piston moves down then up (frames 1 to 4), the orange-red lamp pulses
  (bright on frame 2, dim on frame 4).

[S05] Network duct parts, static. ONE image, aspect ratio 3:2, highest resolution available.
Layout: strict grid of 3 columns x 2 rows, 6 cells. Background: perfectly flat pure magenta (#FF00FF).
Each cell is exactly ONE ground tile seen from above (same angle as the screenshot of the duct shapes); the duct
lies flat on the ground, a low armoured steel conduit about one third of a tile wide with an engraved amber groove
running along its top and bolted collars. Where the duct leaves the cell it must reach the middle of the cell edge
exactly, cut straight, so pieces join seamlessly.
Cells, left to right, then top to bottom:
1. straight piece running left-right, touching the left and right edges
2. straight piece running top-bottom, touching the top and bottom edges
3. cross junction: a round bolted hub in the centre with ducts to all four edges
4. corner: from the right edge to the bottom edge, smooth bend
5. end cap: a short duct from the right edge ending in a closed rounded cap near the centre
6. single node: an isolated round hub with four short closed stubs, touching no edge

[S06] Remnants, static. ONE image, aspect ratio 2:1, highest resolution available.
Layout: strict grid of 2 columns x 1 row. Background: perfectly flat pure magenta (#FF00FF).
1. debris of a destroyed 1x1 ledger machine: bent grey steel plates, a broken drawer, scattered brass tabs, burnt
   cables, lying flat on the ground, about 1.5 tiles wide
2. debris of the destroyed 2x2 Ledger Core: a split vault casing, a cracked dial face, twisted frame bars, about 3
   tiles wide
No glow, no fire, no smoke.

[S07] Building icons, static. ONE image, aspect ratio 3:2, highest resolution available.
Layout: strict grid of 3 columns x 2 rows, 6 cells. Background: perfectly flat pure magenta (#FF00FF).
Style of the attached vanilla icons: a small three-quarter view of the object, painted and detailed but with a
clear silhouette that still reads at 32x32 pixels, filling about 85% of the cell, no outline, no background shape.
Cells: 1. the Ledger Core (S01, lamps lit) 2. a short straight network duct (S05) 3. the Cartridge Rack (S02)
4. the Ledger Desk (S03, screen lit) 5. the Importer (S04, green lamps) 6. the Exporter (S04, orange-red lamps).

[S08] Storage cartridges, icons, static. ONE image, aspect ratio 1:1, highest resolution available.
Layout: strict grid of 2 columns x 2 rows, 4 cells. Background: perfectly flat pure green (#00FF00) (the cartridges
use violet). Style of the attached vanilla item icons, filling about 85% of the cell.
The same object in each cell: a rugged rectangular steel cartridge, like a heavy ledger cassette, seen at three
quarters, with a ribbed grip at one end, a brass connector edge at the other and a coloured label plate on its face;
small notches on the side show the tier. The label plate is plain colour, no text.
Cells: 1. copper label (#D9A659), 1 notch 2. steel-blue label (#73BFF2), 2 notches 3. red label (#F27359), 3 notches
4. violet label (#BF80F2), 4 notches, slightly thicker casing.

[S09] Technology icons, static. ONE image, aspect ratio 1:1, highest resolution available.
Layout: strict grid of 2 columns x 2 rows, 4 cells. Background: perfectly flat pure green (#00FF00).
Style of the attached vanilla technology icons: a bold three-quarter composition, rich detail, strong silhouette,
filling about 90% of the cell.
Cells:
1. Ledger networks: the Ledger Core in the middle linked by amber-grooved ducts to a Cartridge Rack and a Ledger Desk
2. Ledger flow: an Importer and an Exporter on either side of a steel chest, curved amber arrows showing items
   going in and out
3. Dense cartridges: a neat stack of red-label cartridges (#F27359) leaning on each other
4. Vast cartridges: a wall of violet-label cartridges (#BF80F2) slotted in an open rack, faint amber glow

[S10] Item group icon, static. ONE image, aspect ratio 1:1, highest resolution available.
Background: perfectly flat pure magenta (#FF00FF). One emblem centered, about 85% of the image: a round amber
wax-seal style medallion pressed on a grey steel plate, the seal shows an open ledger book crossed by a small cog;
no letters. Same painted style as the vanilla icons.
```

## 5. Blocs à coller seuls

Ces blocs servent pour une nouvelle conversation, ou pour refaire une planche.

Chaque bloc s'utilise avec l'en-tête « Art direction » du prompt maître, et avec ref-07 et ref-02 jointes.

**S04** (exemple de bloc seul)
```text
[S04] Importer and Exporter, animated, 4 frames each. ONE image, aspect ratio 2:1, highest resolution available.
Layout: strict grid of 4 columns x 2 rows, 8 cells. Row 1 = Importer frames 1-4, row 2 = Exporter frames 1-4.
Background: perfectly flat pure magenta (#FF00FF). Object centered, about 65% of the cell, never touching the border.
Both objects: 1x1 tile (same footprint as the iron chest in the screenshot), a compact steel housing that sits
against a neighbouring chest; they do NOT point in a direction (the game draws a separate arrow), so keep them
symmetrical seen from above.
- Importer: a wide funnel-shaped intake on top with a slatted grille and two counter-rotating roller drums inside;
  accent lamps green (#5BE36B) with amber trims. Animation: the rollers turn (stripes shift one quarter per frame),
  the green lamp ring brightens in sequence around the funnel.
- Exporter: a domed top with a central pusher nozzle and a small piston beside it; accent lamps orange-red
  (#FF6A3D) with amber trims. Animation: the piston moves down then up (frames 1 to 4), the orange-red lamp pulses
  (bright on frame 2, dim on frame 4).
Every cell of a row shows the SAME object, pixel-aligned; only the listed details change. No text anywhere.
```

**Relances utiles** (dans la même conversation) :
- `redo S01: the body changes between frames; keep frame 1's body identical in all 8 frames, change only the needle, the lamps and the dial glow.`
- `redo S05: the duct ends do not reach the exact middle of the cell edges; every open end must be centered on the edge and cut straight.`
- `redo Sxx: there is a shadow / floor under the objects; the background must be flat #FF00FF only.`
- `redo Sxx: too saturated; keep the steel muted and grey, only the lamps bright.`

## 6. Après génération

**1. Réception** : enregistrer les images dans `.dev/nano-inbox/` (ou dans le dossier donné par `FL_NANO_INBOX`), sous les noms `S01.png` à `S10.png`. Le suffixe est libre : `S01-v2.png` convient.

**2. Découpe**, de toutes les planches ou de quelques-unes :
```powershell
.dev/venv/Scripts/python -I tools/assets/ledger_art.py process
```
```powershell
.dev/venv/Scripts/python -I tools/assets/ledger_art.py process --sheets S01,S05
```
L'outil :
- détoure le fond chroma, en mesurant sa couleur réelle ;
- découpe la grille ;
- **entités** : produit le corps (image 1, voyants éteints, c'est l'aspect hors ligne), l'ombre et une bande de lueur avec une image par case ;
- **liaisons** : assemble les 16 formes à partir des 6 pièces ;
- produit les débris, les icônes avec mipmaps et les technologies ;
- régénère `prototypes/config/art.lua`.

Les planches de contrôle sont dans `.dev/nano-inbox/_review/Sxx.png`, sur fond en damier. Le format des planches (grille, taille des images, tuiles) se règle dans `tools/assets/sheets.json`.

**3. Branchement automatique** : tout ce qui figure dans `art.lua` remplace le provisoire recoloré. Ce qui manque reste provisoire.
- **Noyau, baie, pupitre, IO** : corps et ombre fixes, plus une surcouche lumineuse animée. Elle passe par les prototypes `ldg-<bloc>-glow` et `scripts/net/glow.lua`, et ne joue que si le réseau est en ligne. Sa vitesse se règle avec `glow_speed` dans `prototypes/config/blocks.lua`.
- **Liaisons** : les 16 variantes.
- **Débris** : corpses `ldg-remnants` et `ldg-core-remnants`.
- **Icônes** : objets, cartouches et technologies.
- **Groupe d'objets** : un onglet « ldg-ledger » apparaît dès que l'icône S10 existe.

**4. Vérification**
```powershell
.dev/venv/Scripts/python -I tools/factorio_check.py
```
```powershell
.dev/venv/Scripts/python -I tools/factorio_rcon.py art-client,refs
```
`art-client` contrôle les captures de jour, de nuit et hors ligne, ainsi que le nombre de surcouches. `refs` permet de comparer avec les captures de référence.

**Test de la chaîne sans vraies images** : la commande suivante fait passer de fausses planches dans une copie du mod.
```powershell
.dev/venv/Scripts/python -I tools/assets/ledger_art.py selftest --keep
```
On peut ensuite vérifier cette copie en jeu :
```powershell
.dev/venv/Scripts/python -I tools/factorio_rcon.py art-client --mod-src .dev/art-selftest/ferrum-ledger
```
