"""Pre-release checks (standard library only). Builds the zip with package_mod.py, then checks:
info.json fields, changelog head matches the version, thumbnail size, en/fr locale keys match, zip contents
(allowed extensions, size), no machine paths / secrets / borrowed names in the mod, git tree clean, tag free.
Usage: python tools/release_check.py        Exit code 0 when everything passes."""
import json
import re
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from project import DIST, MOD_NAME, MOD_SRC, ROOT  # noqa: E402

ALLOWED_EXT = {".lua", ".cfg", ".json", ".txt", ".png", ".ogg"}
MAX_ZIP_MB = 20
THUMB_SIZE = (144, 144)
FORBIDDEN = [  # (label, regex) searched in every text file of the mod
    ("machine path", r"[A-Za-z]:[\\/]+Users|/home/\w+"),
    ("secret", r"(?i)(password|passwd|api[_-]?key|secret|token)\s*[:=]\s*['\"][^'\"]+"),
    ("borrowed name", r"(?i)refined\s*storage"),
]
REQUIRED_INFO = ["name", "version", "title", "author", "factorio_version", "description", "dependencies"]
BANNED_DEPS = ("space-age", "quality", "elevated-rails")

results: list[tuple[bool, str]] = []


def check(ok: bool, what: str) -> None:
    results.append((bool(ok), what))


def locale_keys(path: Path) -> set[str]:
    keys, section = set(), ""
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("["):
            section = line
        elif "=" in line and not line.startswith(";"):
            keys.add(section + line.split("=", 1)[0])
    return keys


def png_size(path: Path) -> tuple[int, int]:
    data = path.read_bytes()[:24]
    return struct.unpack(">II", data[16:24]) if data[:8] == b"\x89PNG\r\n\x1a\n" else (0, 0)


def main() -> int:
    info = json.loads((MOD_SRC / "info.json").read_text(encoding="utf-8"))
    version = info.get("version", "")
    check(all(info.get(k) for k in REQUIRED_INFO), f"info.json has {', '.join(REQUIRED_INFO)}")
    check(info.get("name") == MOD_NAME, f"info.json name = folder name ({MOD_NAME})")
    check(re.fullmatch(r"\d+\.\d+\.\d+", version) is not None, f"version {version} is X.Y.Z")
    check(info.get("factorio_version") == "2.1", "factorio_version 2.1")
    deps = " ".join(info.get("dependencies", []))
    check(not any(b in deps for b in BANNED_DEPS), "no Space Age / Quality dependency")

    head = (MOD_SRC / "changelog.txt").read_text(encoding="utf-8").splitlines()[:3]
    check(len(head) >= 2 and head[0].startswith("-" * 99) and head[1] == f"Version: {version}",
          "changelog starts with a 99-dash line and the current version")
    lic = MOD_SRC / "LICENSE.txt"
    check(lic.exists() and lic.read_text(encoding="utf-8") == (ROOT / "LICENSE.txt").read_text(encoding="utf-8"),
          "LICENSE.txt in the mod, same as the repo's")
    thumb = MOD_SRC / "thumbnail.png"
    check(thumb.exists() and png_size(thumb) == THUMB_SIZE, f"thumbnail.png {THUMB_SIZE[0]}x{THUMB_SIZE[1]}")

    locales = sorted((MOD_SRC / "locale").glob("*/*.cfg"))
    sets = {p.parent.name: locale_keys(p) for p in locales}
    ref = sets.get("en", set())
    for lang, keys in sets.items():
        check(keys == ref, f"locale {lang}: same keys as en ({len(keys)})")

    for label, rx in FORBIDDEN:
        hits = [p.relative_to(ROOT).as_posix() for p in MOD_SRC.rglob("*")
                if p.is_file() and p.suffix in {".lua", ".cfg", ".json", ".txt"}
                and re.search(rx, p.read_text(encoding="utf-8", errors="replace"))]
        check(not hits, f"no {label} in the mod {hits if hits else ''}")

    r = subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "package_mod.py")], capture_output=True, text=True)
    out = DIST / f"{MOD_NAME}_{version}.zip"
    check(r.returncode == 0 and out.exists(), f"package_mod.py -> {out.name}")
    if out.exists():
        with zipfile.ZipFile(out) as z:
            names = [n for n in z.namelist() if not n.endswith("/")]
        check(all(n.startswith(f"{MOD_NAME}_{version}/") for n in names), "zip root folder is <name>_<version>/")
        odd = [n for n in names if Path(n).suffix not in ALLOWED_EXT]
        check(not odd, f"zip file types allowed {odd if odd else ''}")
        check(out.stat().st_size < MAX_ZIP_MB * 1024 * 1024, f"zip under {MAX_ZIP_MB} MB ({out.stat().st_size // 1024} KB)")

    dirty = subprocess.run(["git", "-C", str(ROOT), "status", "--porcelain"], capture_output=True, text=True).stdout.strip()
    check(not dirty, "git tree clean (commit before tagging)")
    tag = subprocess.run(["git", "-C", str(ROOT), "tag", "-l", f"v{version}"], capture_output=True, text=True).stdout.strip()
    check(not tag, f"tag v{version} not used yet")

    for ok, what in results:
        print(f"{'OK  ' if ok else 'FAIL'} {what}")
    failed = sum(1 for ok, _ in results if not ok)
    print(f"RESULT: {'OK' if not failed else f'{failed} FAIL'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
