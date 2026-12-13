"""Reference boards of vanilla icons (style anchor for generated icons), from the local Factorio install.
Writes asset-refs/icons/*.png (git-ignored: Wube art). Needs Pillow. FACTORIO_PATH from env or .dev/local.env.
Usage: .dev/venv/Scripts/python -I tools/assets/icon_refs.py"""
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import factorio_check as fc  # noqa: E402
from project import ROOT  # noqa: E402

BOARDS = {  # board name -> (folder under data/base/graphics, size of the first mip, names)
    "icons-buildings": ("icons", 64, ["steel-chest", "iron-chest", "accumulator", "constant-combinator", "substation",
                                      "roboport", "assembling-machine-2", "fast-inserter", "radar", "lab"]),
    "icons-items": ("icons", 64, ["electronic-circuit", "advanced-circuit", "processing-unit", "low-density-structure",
                                  "battery", "copper-cable", "plastic-bar", "steel-plate", "flying-robot-frame", "engine-unit"]),
    "icons-current-ledger": ("icons", 64, ["accumulator", "copper-cable", "steel-chest", "constant-combinator",
                                           "iron-chest", "iron-chest"]),
    "tech": ("technology", 256, ["logistic-system", "construction-robotics", "electric-energy-acumulators",
                                 "circuit-network", "advanced-circuit", "logistics-2"]),
}
PAD, BG = 16, (49, 49, 49)  # Factorio slot grey


def main() -> int:
    base = Path(fc.load_env()["FACTORIO_PATH"]) / "data" / "base" / "graphics"
    out = ROOT / "asset-refs" / "icons"
    out.mkdir(parents=True, exist_ok=True)
    for board, (folder, size, names) in BOARDS.items():
        cells = []
        for n in names:
            src = base / folder / f"{n}.png"
            if not src.exists():
                print(f"  missing {src.name}")
                continue
            cells.append(Image.open(src).convert("RGBA").crop((0, 0, size, size)))
        sheet = Image.new("RGBA", (PAD + len(cells) * (size + PAD), size + 2 * PAD), BG + (255,))
        for i, c in enumerate(cells):
            sheet.alpha_composite(c, (PAD + i * (size + PAD), PAD))
        if size == 64:  # icons are drawn small in game: also show them at 2x, nearest, to read the pixels
            sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST)
        sheet.save(out / f"{board}.png")
        print(f"OK {board}.png ({len(cells)} icons)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
