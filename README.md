# Ferrum Ledger

Mod Factorio 2.1 (jeu de base, sans Space Age ni Quality) : un **registre de stockage en réseau**. Les objets sont rangés sous forme de comptes sur des cartouches ; un seul pupitre, avec recherche, atteint tout le réseau ; importeurs et exportateurs relient coffres et machines.

**Installer** : télécharger `ferrum-ledger-installer.zip` dans la dernière release GitHub, tout extraire, quitter Factorio, lancer `install-ferrum-ledger.bat` (Factorio Steam, Windows). Autres versions : copier `ferrum-ledger_<version>.zip` dans le dossier `mods`.

## En jeu
| Bloc | Rôle |
|---|---|
| **Noyau** (2×2) | cœur du réseau, consomme l'électricité (100 kW + 5 kW par bloc + 10 kW par cartouche) |
| **Liaison** (1×1) | relie les blocs ; les blocs qui se touchent sont aussi reliés |
| **Baie** (1×1) | 8 emplacements de cartouches ; panneau latéral avec le remplissage de chaque cartouche |
| **Pupitre** (1×1) | terminal : recherche (nom interne ou traduit), tri, filtre par groupe, prendre 1 / moitié / pile / tout, déposer la main ou tout l'inventaire |
| **Importeur / exportateur** | cible automatique (bouton « Cible suivante », flèche ambre), 5 filtres ; exportateur : quantité à maintenir, vide = pousser |

Cartouches : 4k / 16 types, 16k / 32, 64k / 64, 256k / 128. Leur contenu reste dans la cartouche quand on la retire, la mine ou la détruit.
Technologies : *Réseaux du registre*, *Flux du registre*, *Cartouches denses*, *Cartouches vastes*.
Un réseau sans noyau, avec deux noyaux ou sans courant est hors ligne : rien n'entre ni ne sort, rien n'est perdu.

| Dossier | Rôle |
|---|---|
| `mod/ferrum-ledger/` | le mod (racine du zip) |
| `tests/` | tests Lua purs (hors zip) |
| `tools/` | outillage Python : build, tests, chargement en jeu, scénarios RCON |
| `docs/` | spec, plan, liste des graphismes à produire |
| `installer/` | `install-ferrum-ledger.bat` (Steam) |
| `site/` | site vitrine (GitHub Pages) |
| `.github/workflows/` | Release (tag `v*` → zip + installeur) et Site (Pages) |
| `.dev/` | local, non versionné : venv, config Factorio isolée, saves, logs |

## Build
```powershell
python tools/package_mod.py          # dist/ferrum-ledger_<version>.zip
```
```powershell
python tools/build_installer.py      # dist/ferrum-ledger-installer.zip (zip du mod + .bat)
```
```powershell
python tools/build_site.py --repo OWNER/NAME   # _site/ (aperçu local du site)
```
```powershell
python tools/release_check.py        # vérifications d'avant publication (zip, info.json, locales, fichiers interdits)
```

## Développement (tests et jeu)
```powershell
python -m venv .dev/venv
```
```powershell
.dev/venv/Scripts/python -m pip install lupa pillow
```
Créer `.dev/local.env` avec `FACTORIO_PATH=<dossier d'installation de Factorio>` (ou définir la variable d'environnement).
```powershell
.dev/venv/Scripts/python -I tools/run_tests.py            # tests purs, Lua 5.2 réel
```
```powershell
.dev/venv/Scripts/python -I tools/factorio_check.py       # crée une partie + benchmark, analyse le log
```
```powershell
.dev/venv/Scripts/python -I tools/factorio_rcon.py all    # serveur sans affichage : cycle de vie, IO, cas limites, perf, migration
```
```powershell
.dev/venv/Scripts/python -I tools/factorio_rcon.py m1-client,m2-client,m3-client,mp   # client fenêtré : GUI, captures, désync
```
Les outils n'utilisent jamais le profil Factorio de l'utilisateur : config, mods, saves et logs sont dans `.dev/`. La commande `/ldg-dev` (admins et RCON) sert aux scénarios.

## Publier une version
Rien n'est publié sans l'accord explicite de Fowks.
Version actuelle : **0.5.0** (première release : 0.4.0). Sur le mod portal, choisir la licence « CC BY-NC-SA 4.0 ».
1. Monter `version` dans `mod/ferrum-ledger/info.json` et ajouter le bloc en tête de `changelog.txt`.
2. `python tools/release_check.py` puis la batterie complète (`run_tests`, `factorio_check --zip`, `factorio_rcon all` + scénarios clients).
3. Tag `v<version>` et push du tag (branche `main`) : l'Action **Release** construit le zip et l'installeur et les attache à la GitHub Release ; l'Action **Site** redéploie la page. Activer Pages (source : GitHub Actions) dans les réglages du dépôt.
4. Mod portal : envoi manuel du zip, licence « CC BY-NC-SA 4.0 ».

## Licence
[CC BY-NC-SA 4.0](LICENSE.txt) : partage et adaptation autorisés avec mention de l'auteur, sans usage commercial, sous la même licence. Les graphismes de Factorio restent la propriété de Wube Software.

Graphismes : propres au mod depuis la 0.5.0 (planches Nano Banana découpées par `tools/assets/ledger_art.py`, voir `docs/assets.md`).
