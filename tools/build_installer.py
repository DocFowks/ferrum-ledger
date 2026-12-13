"""Builds dist/<name>-installer.zip: the mod zip dist/<name>_<version>.zip (made first by
tools/package_mod.py) plus installer/install-<name>.bat (CRLF) and a short LISEZMOI.txt.

The installer name has no version on purpose: the website links to
releases/latest/download/<name>-installer.zip, which then always serves the newest release.

Usage: python tools/build_installer.py   (stdlib only; same call locally and in CI)."""
import json
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from project import DIST, MOD_NAME, MOD_SRC as MOD, ROOT  # noqa: E402

BAT = ROOT / "installer" / f"install-{MOD_NAME}.bat"
INSTALLER_NAME = f"{MOD_NAME}-installer.zip"
TITLE = json.loads((MOD / "info.json").read_text(encoding="utf-8"))["title"]

README = """{title} {version} - installeur pour Factorio (version Steam, Windows)

1. Extraire tout ce zip dans un dossier (clic droit > Extraire tout).
2. Quitter Factorio.
3. Double-cliquer sur {bat}.

Le .bat trouve Factorio via Steam, copie {mod_zip} dans le dossier mods
(%APPDATA%\\Factorio\\mods), retire les anciennes versions de {title} et active le mod.

Installation manuelle (autre version de Factorio) : copier {mod_zip} dans le dossier mods,
puis activer {title} dans Menu > Mods.
"""


def main() -> int:
    version = json.loads((MOD / "info.json").read_text(encoding="utf-8"))["version"]
    mod_zip = DIST / f"{MOD_NAME}_{version}.zip"
    if not mod_zip.is_file():
        print(f"FAIL {mod_zip.relative_to(ROOT)} missing: run tools/package_mod.py first")
        return 1
    bat = BAT.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    out = DIST / INSTALLER_NAME
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.write(mod_zip, mod_zip.name, compress_type=zipfile.ZIP_STORED)  # already compressed
        z.writestr(BAT.name, bat)
        z.writestr("LISEZMOI.txt", README.format(title=TITLE, version=version, mod_zip=mod_zip.name, bat=BAT.name).replace("\n", "\r\n"))
    with zipfile.ZipFile(out) as z:
        names = sorted(z.namelist())
        bad = z.testzip()
    expected = sorted([mod_zip.name, BAT.name, "LISEZMOI.txt"])
    if bad or names != expected:
        print(f"FAIL installer content {names} (bad={bad})")
        return 1
    print(f"OK {out.relative_to(ROOT)}: {', '.join(names)}, {out.stat().st_size / 1e6:.2f} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
