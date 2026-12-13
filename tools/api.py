"""Look up the local Factorio API docs (doc-html/runtime-api.json, prototype-api.json) before using an API.

Usage: python -I tools/api.py runtime LuaEntity.power_usage   (class.member, event name, concept, define)
       python -I tools/api.py prototype ContainerPrototype.inventory_type
       python -I tools/api.py runtime LuaEntity --grep spill     (members whose name contains the text)
Config: FACTORIO_PATH (environment or .dev/local.env)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import factorio_check as fc  # noqa: E402


def short(obj: dict) -> str:
    keys = ("name", "type", "description", "read_type", "write_type", "optional", "default", "parameters",
            "return_values", "properties", "data", "variant_parameter_groups", "values", "parent", "abstract", "typename")
    out = {k: obj[k] for k in keys if k in obj}
    return json.dumps(out, indent=1, ensure_ascii=False)[:3000]


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__); return 2
    stage, query = sys.argv[1], sys.argv[2]
    grep = sys.argv[4] if len(sys.argv) > 4 and sys.argv[3] == "--grep" else None
    doc = json.loads((Path(fc.load_env()["FACTORIO_PATH"]) / "doc-html" / f"{stage}-api.json").read_text(encoding="utf-8"))
    head, _, member = query.partition(".")
    for section in ("classes", "prototypes", "events", "concepts", "defines", "types"):
        for obj in doc.get(section, []):
            if obj.get("name") != head:
                continue
            members = obj.get("attributes", []) + obj.get("methods", []) + obj.get("properties", [])
            if grep:
                print(f"{section}/{head}:", sorted(m["name"] for m in members if grep in m["name"]))
                return 0
            if not member:
                print(f"{section}/{head}"); print(short(obj))
                print("members:", sorted(m["name"] for m in members))
                return 0
            for m in members:
                if m["name"] == member:
                    print(f"{section}/{head}.{member}"); print(short(m)); return 0
            print(f"{head} has no member {member}"); return 1
    print("not found:", head); return 1


if __name__ == "__main__":
    sys.exit(main())
