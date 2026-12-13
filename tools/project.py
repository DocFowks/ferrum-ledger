"""Project layout shared by the tools: the mod is the single folder under mod/ that holds an info.json.
Its name comes from that info.json (never hardcoded here), so renaming the mod is folder + info.json + identity.lua."""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEV = ROOT / ".dev"
TESTS = ROOT / "tests"
DIST = ROOT / "dist"


def _find_mod() -> tuple[str, Path]:
    found = [p.parent for p in sorted((ROOT / "mod").glob("*/info.json"))]
    if len(found) != 1:
        sys.exit(f"[project] expected exactly one mod/<name>/info.json, found {len(found)}")
    name = json.loads((found[0] / "info.json").read_text(encoding="utf-8"))["name"]
    if name != found[0].name:
        sys.exit(f"[project] info.json name '{name}' != folder '{found[0].name}'")
    return name, found[0]


MOD_NAME, MOD_SRC = _find_mod()
LOG_TAG = f"[{MOD_NAME}]"
