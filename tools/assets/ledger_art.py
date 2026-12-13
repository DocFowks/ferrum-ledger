"""Nano Banana sheets -> Ferrum Ledger graphics (layout in tools/assets/sheets.json).

Commands:
  process [--sheets S01,S02] [--mod-root DIR]   slice every sheet found in the inbox, write the PNGs under
                                                <mod>/graphics, regenerate <mod>/prototypes/config/art.lua, and
                                                draw review boards (<inbox>/_review/Sxx.png, checkerboard)
  index [--mod-root DIR]                        only regenerate art.lua from the PNGs present
  selftest [--keep]                             synthetic sheets through the whole chain into a copy of the mod
                                                (.dev/art-selftest), validated; --keep leaves it for a game check

Entities (S01-S04): frame 1 gives the body (lit pixels dimmed: the body is the "offline" look) and the shadow;
each frame's lit pixels (bright and saturated) give one frame of the glow overlay, played by script while the
network is online. Every frame is scaled like frame 1 and bottom-aligned on it, so a drifting body does not
shake the glow. Lines (S05): 6 parts -> the 16 neighbour shapes (mask N=1 E=2 S=4 W=8), in one 16-frame strip.
Inbox: FL_NANO_INBOX or .dev/nano-inbox; files named Sxx*.png map to sheet Sxx.
Usage: .dev/venv/Scripts/python -I tools/assets/ledger_art.py <command>  (Pillow + numpy)."""
from __future__ import annotations

import argparse
import json
import math
import os
import random
import re
import shutil
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent))
import prepare_asset as pa  # noqa: E402
from project import DEV, MOD_SRC, ROOT  # noqa: E402

CONFIG = HERE / "sheets.json"
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".webp"}
LINE_MASKS = 16


def config() -> dict:
    return json.loads(CONFIG.read_text(encoding="utf-8"))


# --------------------------------------------------------------------------- slicing

def split_points(occ: np.ndarray, parts: int) -> list[int]:
    """Cut positions along one axis: lowest-occupancy line near each expected boundary (from Brood Delve)."""
    n = len(occ)
    cuts, step = [0], n / parts
    for j in range(1, parts):
        exp = int(j * step)
        lo, hi = max(1, int(exp - 0.2 * step)), min(n - 1, int(exp + 0.2 * step))
        window = occ[lo:hi]
        best = np.flatnonzero(window == window.min())
        cuts.append(lo + int(best[np.argmin(np.abs(best + lo - exp))]))
    cuts.append(n)
    return cuts


def edge_despill(img: Image.Image, chroma: tuple[int, int, int], reach: float) -> Image.Image:
    """Removes the chroma tint from a band along the cut-out's outline (`reach` x the image's short side). key_out
    only despills soft edges: generators leave a dark, fully opaque, chroma-tinted rim."""
    dom = [i for i in range(3) if chroma[i] >= 128]
    oth = [i for i in range(3) if chroma[i] < 128]
    if not dom or not oth:
        return img
    r = max(1, round(min(img.size) * reach))
    hole = img.getchannel("A").point(lambda v: 255 if v < 250 else 0).filter(ImageFilter.MaxFilter(2 * r + 1))
    arr = np.asarray(img, dtype=np.int16).copy()
    band = (np.asarray(hole) > 0) & (arr[..., 3] > 0)
    spill = np.clip(arr[..., dom].min(axis=-1) - arr[..., oth].max(axis=-1), 0, None)
    for i in dom:
        arr[..., i] = np.where(band, arr[..., i] - spill, arr[..., i])
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def main_blob(img: Image.Image, gap: float = 0.02) -> Image.Image:
    """Keeps the main object of a cell: along each axis, the heaviest run of occupied lines (runs closer than
    `gap` x length are merged). Drops a neighbour's part that a grid cut left in the cell."""
    arr = np.asarray(img).copy()
    for axis in (0, 1):
        a = arr[..., 3].astype(np.int64)
        prof = a.sum(axis=axis)
        occ = prof > 255 * 2
        runs, start, last, tol = [], None, None, max(1, int(len(prof) * gap))
        for i in np.flatnonzero(occ):
            if start is None or i - last > tol:
                if start is not None:
                    runs.append((start, last))
                start = i
            last = i
        if start is not None:
            runs.append((start, last))
        if len(runs) > 1:
            lo, hi = max(runs, key=lambda r: prof[r[0]:r[1] + 1].sum())
            keep = np.zeros(len(prof), bool)
            keep[lo:hi + 1] = True
            if axis == 0:
                arr[:, ~keep] = 0
            else:
                arr[~keep, :] = 0
    return Image.fromarray(arr, "RGBA")


def slice_sheet(img: Image.Image, sheet: dict, cfg: dict, warnings: list[str]) -> list[Image.Image]:
    """Keyed cells in reading order. The background colour is measured (generators rarely hit the exact hex)."""
    nominal = pa.hex_rgb(cfg["chromas"][sheet["chroma"]])
    bg = pa.detect_background(img)
    if math.dist(bg, nominal) > 80:
        warnings.append(f"{sheet['id']}: background {bg} far from {sheet['chroma']} {nominal}: check the image")
    keyed = edge_despill(pa.key_out(img, bg), bg, cfg["edge_despill"])
    if sheet["cols"] * sheet["rows"] == 1:
        boxes = [(0, 0, img.width, img.height)]
    else:
        alpha = np.asarray(keyed.getchannel("A")) > pa.ALPHA_THRESHOLD
        xs, ys = split_points(alpha.sum(axis=0), sheet["cols"]), split_points(alpha.sum(axis=1), sheet["rows"])
        boxes = [(xs[c], ys[r], xs[c + 1], ys[r + 1]) for r in range(sheet["rows"]) for c in range(sheet["cols"])]
    return [keyed.crop(b) for b in boxes]


# --------------------------------------------------------------------------- layers

def lit_mask(arr: np.ndarray, g: dict) -> np.ndarray:
    hi, lo = arr[..., :3].max(axis=-1), arr[..., :3].min(axis=-1)
    return (arr[..., 3] > 128) & (hi >= g["min"]) & ((hi - lo) >= g["sat"])


def place(obj: Image.Image, ratio: float, frame: tuple[int, int], bottom: int | None) -> tuple[Image.Image, int]:
    """Scaled object on a transparent frame, centered horizontally; bottom edge at `bottom` (None: centered)."""
    fw, fh = frame
    o = obj.resize((max(1, round(obj.width * ratio)), max(1, round(obj.height * ratio))), Image.LANCZOS)
    y = (fh - o.height) // 2 if bottom is None else bottom - o.height
    canvas = Image.new("RGBA", (fw, fh), (0, 0, 0, 0))
    canvas.paste(o, ((fw - o.width) // 2, y), o)
    return canvas, y + o.height


def shadow_of(main: Image.Image, s: dict) -> Image.Image:
    fw, _ = main.size
    sil = main.getchannel("A").point(lambda v: s["alpha"] if v > 40 else 0)
    dx = int(fw * s["offset"])  # vanilla shadows fall to the right of the object
    sil = sil.transform(sil.size, Image.AFFINE, (1, 0, -dx, 0, 1, 0), resample=Image.BILINEAR)
    return Image.merge("LA", (Image.new("L", main.size, 0), sil.filter(ImageFilter.GaussianBlur(s["blur"]))))


def entity_layers(cells: list[Image.Image], e: dict, cfg: dict) -> dict[str, Image.Image]:
    """main (body, lights off), shadow, glow (one frame per cell, strip)."""
    g = cfg["glow"]
    frames = [pa.trim(main_blob(cells[i])) for i in e["cells"]]
    fw, fh = e["frame"]
    first = frames[0]
    ratio = min(e["tiles"] * pa.TILE_PX * e["fill"] / first.width, fw / first.width, fh / first.height)
    # lit pixels are found at full resolution (a lamp is 2 px once scaled), then body and glow share one placement
    lits = [glow_layer(f, g) for f in frames]
    body = np.asarray(frames[0], dtype=np.float32).copy()
    lit0 = lit_mask(body.astype(np.int16), g)
    # the painted bloom around a lamp goes dark with it: saturated pixels near a lit one
    r = max(1, round(first.width * g["halo"]))
    near = np.asarray(Image.fromarray((lit0 * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * r + 1))) > 0
    rgb = body[..., :3]
    bloom = near & ((rgb.max(axis=-1) - rgb.min(axis=-1)) >= g["sat"] / 2)
    body[..., :3] = np.where((lit0 | bloom)[..., None], rgb * g["dim"], rgb)
    main, bottom = place(Image.fromarray(np.clip(body, 0, 255).astype(np.uint8), "RGBA"), ratio, (fw, fh), None)
    strip = Image.new("RGBA", (fw * len(frames), fh), (0, 0, 0, 0))
    for k, (f, lit) in enumerate(zip(frames, lits)):
        # each frame is bottom-aligned to the body: generators shift the object a little between cells
        img, _ = place(lit, ratio, (fw, fh), bottom)
        strip.paste(img, (k * fw, 0))
    return {"": main, "-shadow": shadow_of(main, cfg["shadow"]), "-glow": strip}


def glow_layer(frame: Image.Image, g: dict) -> Image.Image:
    """Lit pixels of one frame over a soft halo of themselves (additive overlay: black = nothing)."""
    arr = np.asarray(frame, dtype=np.int16)
    lit = np.where(lit_mask(arr, g)[..., None], arr, 0).astype(np.uint8)
    core = Image.fromarray(lit, "RGBA")
    r = max(1, round(frame.width * g["halo"]))
    halo = core.filter(ImageFilter.GaussianBlur(r))
    halo.putalpha(halo.getchannel("A").point(lambda v: int(min(255, v * 2) * g["halo_alpha"])))  # blur thins it
    out = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    out.alpha_composite(halo)
    out.alpha_composite(core)
    return out


def rotate(img: Image.Image, quarter_turns: int) -> Image.Image:
    """Clockwise quarter turns (screen space: E -> S -> W -> N)."""
    return img.rotate(-90 * quarter_turns, expand=False) if quarter_turns % 4 else img


def line_strip(cells: list[Image.Image], sheet: dict) -> Image.Image:
    """16 tiles, frame k = neighbour mask k (N=1 E=2 S=4 W=8). One scale for every part: the straight piece's
    length is one tile."""
    t = sheet["tile"]
    parts = {k: pa.trim(main_blob(cells[i])) for k, i in sheet["parts"].items()}
    s = t / parts["straight_h"].width

    def scaled(k: str) -> Image.Image:
        p = parts[k]
        return p.resize((max(1, round(p.width * s)), max(1, round(p.height * s))), Image.LANCZOS)

    def tile_with(img: Image.Image, anchor: str) -> Image.Image:
        canvas = Image.new("RGBA", (t, t), (0, 0, 0, 0))
        x = {"center": (t - img.width) // 2, "right": t - img.width}[anchor.split("-")[0]]
        y = {"center": (t - img.height) // 2, "bottom": t - img.height}[anchor.split("-")[1]]
        canvas.paste(img, (x, y), img)
        return canvas

    straight_h = tile_with(scaled("straight_h"), "center-center")
    straight_v = tile_with(scaled("straight_v"), "center-center")
    cross = tile_with(scaled("cross").resize((t, t), Image.LANCZOS), "center-center")
    corner_es = tile_with(scaled("corner_es"), "right-bottom")
    end_e = tile_with(scaled("end_e"), "right-center")
    single = tile_with(scaled("single"), "center-center")
    hub = int(t * sheet["hub"])
    c = t // 2
    arm_box = {1: (0, 0, t, c - hub), 2: (c + hub, 0, t, t), 4: (0, c + hub, t, t), 8: (0, 0, c - hub, t)}
    turns = {2: 0, 4: 1, 8: 2, 1: 3}  # end cap / corner drawn toward E (end) or E+S (corner)

    def variant(mask: int) -> Image.Image:
        bits = [b for b in (1, 2, 4, 8) if mask & b]
        if not bits:
            return single
        if len(bits) == 1:
            return rotate(end_e, turns[bits[0]])
        if mask == 2 | 8:
            return straight_h
        if mask == 1 | 4:
            return straight_v
        if len(bits) == 2:  # corner: the bit pair turned to E+S
            for b in (2, 4, 8, 1):
                nxt = {2: 4, 4: 8, 8: 1, 1: 2}[b]
                if mask == b | nxt:
                    return rotate(corner_es, turns[b])
        img = cross.copy()  # T or cross: clear the missing arms of the cross
        for b in (1, 2, 4, 8):
            if not mask & b:
                ImageDraw.Draw(img).rectangle(arm_box[b], fill=(0, 0, 0, 0))
        return img

    strip = Image.new("RGBA", (t * LINE_MASKS, t), (0, 0, 0, 0))
    for m in range(LINE_MASKS):
        strip.paste(variant(m), (m * t, 0))
    return strip


def remnant(cell: Image.Image, r: dict) -> Image.Image:
    obj = pa.trim(cell)
    fw, fh = r["frame"]
    ratio = min(r["tiles"] * pa.TILE_PX / obj.width, fw / obj.width, fh / obj.height)
    return place(obj, ratio, (fw, fh), None)[0]


# --------------------------------------------------------------------------- art.lua

def lua_value(v, indent: str = "") -> str:
    if isinstance(v, dict):
        inner = indent + "  "
        items = [f"{inner}{k if re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]*', k) else '[' + json.dumps(k) + ']'} = "
                 f"{lua_value(v[k], inner)}," for k in sorted(v)]
        return "{\n" + "\n".join(items) + f"\n{indent}}}" if items else "{}"
    if isinstance(v, (list, tuple)):
        return "{ " + ", ".join(lua_value(x, indent) for x in v) + " }"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return f"{v:g}"
    return json.dumps(v)


def build_index(mod_root: Path, cfg: dict) -> dict:
    """What art.lua declares: only the files present under graphics/ (paths relative to the mod root)."""
    def has(rel: str) -> bool:
        return (mod_root / rel).exists()

    art: dict = {"entities": {}, "icons": {}, "technology": {}, "remnants": {}}
    sh = cfg["shadow"]["shift_px"] / 32
    for sheet in cfg["sheets"]:
        kind = sheet["kind"]
        if kind == "entity":
            for e in sheet["entities"]:
                base = f"graphics/entity/{e['name']}"
                if all(has(f"{base}{s}.png") for s in ("", "-shadow", "-glow")):
                    w, h = e["frame"]
                    lift = -e["tiles"] * e["lift"]
                    art["entities"][e["name"]] = {
                        "main": {"file": f"{base}.png", "width": w, "height": h, "shift": [0, lift]},
                        "shadow": {"file": f"{base}-shadow.png", "width": w, "height": h, "shift": [sh, lift]},
                        "glow": {"file": f"{base}-glow.png", "width": w, "height": h, "shift": [0, lift],
                                 "frame_count": len(e["cells"]), "line_length": len(e["cells"])},
                    }
        elif kind == "line":
            rel = f"graphics/entity/{sheet['name']}.png"
            if has(rel):
                art["line"] = {"file": rel, "size": sheet["tile"], "count": LINE_MASKS}
        elif kind == "remnants":
            for r in sheet["remnants"]:
                rel = f"graphics/entity/{r['name']}.png"
                if has(rel):
                    art["remnants"][r["name"]] = {"file": rel, "width": r["frame"][0], "height": r["frame"][1]}
        elif kind == "icons":
            size = pa.PROFILES[sheet["profile"]][0]
            for n in sheet["names"]:
                rel = f"graphics/{sheet['folder']}/{n}.png"
                if has(rel):
                    target = art["technology"] if sheet["folder"] == "technology" else art["icons"]
                    target[n] = {"file": rel, "size": size}
    return art


def write_index(mod_root: Path, cfg: dict) -> dict:
    art = build_index(mod_root, cfg)
    out = mod_root / "prototypes" / "config" / "art.lua"
    out.write_text("-- GENERATED by tools/assets/ledger_art.py from the PNGs under graphics/: do not edit.\n"
                   "-- Missing entries fall back to the recoloured vanilla placeholders.\n"
                   f"return {lua_value(art)}\n", encoding="utf-8", newline="\n")
    return art


# --------------------------------------------------------------------------- process

def checker(size: int) -> Image.Image:
    bg = Image.new("RGB", (size, size), (200, 200, 200))
    d = ImageDraw.Draw(bg)
    for y in range(0, size, 16):
        for x in range(0, size, 16):
            if (x // 16 + y // 16) % 2:
                d.rectangle((x, y, x + 15, y + 15), fill=(150, 150, 150))
    return bg


def review_board(files: list[Path], out: Path) -> None:
    """Every written file on a checkerboard, at most 1024 px wide each, stacked."""
    ims = []
    for p in files:
        im = Image.open(p).convert("RGBA")
        if im.width > 1024:
            im = im.resize((1024, max(1, im.height * 1024 // im.width)), Image.NEAREST)
        if im.width < 256:
            k = 256 // im.width
            im = im.resize((im.width * k, im.height * k), Image.NEAREST)
        ims.append((p.name, im))
    w = max(im.width for _, im in ims) + 16
    h = sum(im.height + 28 for _, im in ims) + 8
    board = Image.new("RGB", (w, h), (40, 40, 40))
    d = ImageDraw.Draw(board)
    y = 8
    for name, im in ims:
        d.text((8, y), name, fill=(230, 230, 230))
        cb = checker(max(im.width, im.height)).crop((0, 0, im.width, im.height))
        cb.paste(im, (0, 0), im)
        board.paste(cb, (8, y + 16))
        y += im.height + 28
    out.parent.mkdir(parents=True, exist_ok=True)
    board.save(out)


def map_inbox(inbox: Path, ids: list[str]) -> dict[str, Path]:
    found = {}
    for p in sorted(inbox.iterdir()) if inbox.exists() else []:
        m = re.match(r"(?i)(s\d{2})(?!\d)", p.stem)
        if p.is_file() and p.suffix.lower() in IMAGE_EXT and m and m.group(1).upper() in ids:
            found[m.group(1).upper()] = p
    return found


def process_sheet(img: Image.Image, sheet: dict, cfg: dict, mod_root: Path, warnings: list[str]) -> list[Path]:
    cells = slice_sheet(img, sheet, cfg, warnings)
    ent_dir = mod_root / "graphics" / "entity"
    ent_dir.mkdir(parents=True, exist_ok=True)
    written: list[Path] = []
    kind = sheet["kind"]
    if kind == "entity":
        for e in sheet["entities"]:
            for suffix, im in entity_layers(cells, e, cfg).items():
                p = ent_dir / f"{e['name']}{suffix}.png"
                im.save(p, optimize=True)
                written.append(p)
    elif kind == "line":
        p = ent_dir / f"{sheet['name']}.png"
        line_strip(cells, sheet).save(p, optimize=True)
        written.append(p)
    elif kind == "remnants":
        for r in sheet["remnants"]:
            p = ent_dir / f"{r['name']}.png"
            remnant(cells[r["cell"]], r).save(p, optimize=True)
            written.append(p)
    elif kind == "icons":
        folder = mod_root / "graphics" / sheet["folder"]
        folder.mkdir(parents=True, exist_ok=True)
        for n, cell in zip(sheet["names"], cells):
            p = folder / f"{n}.png"
            pa.make_png(cell, sheet["profile"], sheet["fill"]).save(p, optimize=True)
            written.append(p)
    return written


def process(inbox: Path, mod_root: Path, only: set[str] | None, cfg: dict) -> int:
    sheets = [s for s in cfg["sheets"] if not only or s["id"] in only]
    found = map_inbox(inbox, [s["id"] for s in sheets])
    warnings: list[str] = []
    failed = 0
    for s in sheets:
        if s["id"] not in found:
            print(f"  -- {s['id']}: no image in {inbox}")
            continue
        try:
            files = process_sheet(Image.open(found[s["id"]]), s, cfg, mod_root, warnings)
            review_board(files, inbox / "_review" / f"{s['id']}.png")
            print(f"  OK {s['id']}: {', '.join(f.name for f in files)}")
        except Exception as exc:  # one bad sheet must not stop the others
            failed += 1
            print(f"  FAIL {s['id']}: {exc}")
    art = write_index(mod_root, cfg)
    for w in warnings:
        print(f"  ! {w}")
    print(f"art.lua: {len(art['entities'])} entities, line={'line' in art}, {len(art['remnants'])} remnants, "
          f"{len(art['icons'])} icons, {len(art['technology'])} technologies")
    return 1 if failed else 0


# --------------------------------------------------------------------------- selftest

def fake_sheet(sheet: dict, cfg: dict, rng: random.Random, cell: int = 480) -> Image.Image:
    """Synthetic generation on the sheet chroma: a grey body with amber lamps that change per frame; duct parts
    reaching the cell edges for the line sheet."""
    cols, rows = sheet["cols"], sheet["rows"]
    img = Image.new("RGB", (cols * cell, rows * cell), pa.hex_rgb(cfg["chromas"][sheet["chroma"]]))
    d = ImageDraw.Draw(img)
    for i in range(cols * rows):
        ox, oy = (i % cols) * cell, (i // cols) * cell
        cx, cy = ox + cell // 2 + rng.randint(-6, 6), oy + cell // 2 + rng.randint(-6, 6)
        if sheet["kind"] == "line":
            m, w = int(cell * 0.12), int(cell * 0.1)
            l, r, top, bot = ox + m, ox + cell - m, oy + m, oy + cell - m
            grey = (110, 112, 118)
            if i == 0:
                d.rectangle((l, cy - w, r, cy + w), fill=grey)
            elif i == 1:
                d.rectangle((cx - w, top, cx + w, bot), fill=grey)
            elif i == 2:
                d.rectangle((l, cy - w, r, cy + w), fill=grey)
                d.rectangle((cx - w, top, cx + w, bot), fill=grey)
            elif i == 3:
                d.rectangle((cx - w, cy - w, r, cy + w), fill=grey)
                d.rectangle((cx - w, cy - w, cx + w, bot), fill=grey)
            elif i == 4:
                d.rectangle((cx - w, cy - w, r, cy + w), fill=grey)
            else:
                d.ellipse((cx - 2 * w, cy - 2 * w, cx + 2 * w, cy + 2 * w), fill=grey)
            continue
        rad = int(cell * 0.3)
        d.rectangle((cx - rad, cy - rad, cx + rad, cy + rad), fill=(96, 98, 104))
        d.rectangle((cx - rad + 10, cy - rad + 10, cx + rad - 10, cy - rad + 40), fill=(70, 72, 78))
        for k in range(4):
            on = (k == i % 4)
            col = (255, 184, 64) if on else (90, 70, 40)
            lx = cx - rad + 30 + k * (2 * rad - 60) // 3
            d.ellipse((lx - 12, cy + rad - 50, lx + 12, cy + rad - 26), fill=col)
    return img


def cmd_selftest(a) -> int:
    cfg = config()
    root = DEV / "art-selftest"
    if root.exists():
        shutil.rmtree(root)
    mod_root = root / MOD_SRC.name
    shutil.copytree(MOD_SRC, mod_root)
    inbox = root / "inbox"
    inbox.mkdir()
    rng = random.Random(7)
    for s in cfg["sheets"]:
        fake_sheet(s, cfg, rng).save(inbox / f"{s['id']}.png")
    rc = process(inbox, mod_root, None, cfg)
    art = build_index(mod_root, cfg)
    checks = []

    def check(name, ok):
        checks.append(ok)
        print(f"  {'OK ' if ok else 'FAIL'} {name}")

    n_ent = sum(len(s["entities"]) for s in cfg["sheets"] if s["kind"] == "entity")
    n_icons = sum(len(s["names"]) for s in cfg["sheets"] if s["kind"] == "icons" and s["folder"] != "technology")
    check("process ran without failure", rc == 0)
    check(f"{n_ent} entities indexed", len(art["entities"]) == n_ent)
    check("line strip 16 x 64", "line" in art and Image.open(mod_root / art["line"]["file"]).size == (64 * LINE_MASKS, 64))
    check(f"{n_icons} icons + 4 technologies", len(art["icons"]) == n_icons and len(art["technology"]) == 4)
    core = art["entities"].get("core", {})
    if core:
        g = Image.open(mod_root / core["glow"]["file"])
        check("core glow strip has one frame per cell", g.size == (core["glow"]["width"] * core["glow"]["frame_count"], core["glow"]["height"]))
        frames = [np.asarray(g.crop((k * core["glow"]["width"], 0, (k + 1) * core["glow"]["width"], g.height)))[..., 3].sum()
                  for k in range(core["glow"]["frame_count"])]
        check("every glow frame has lit pixels", all(f > 0 for f in frames))
        main = np.asarray(Image.open(mod_root / core["main"]["file"]).convert("RGBA"), dtype=np.int16)
        check("body has no lit lamp left (offline look)", not lit_mask(main, cfg["glow"]).any())
    strip = np.asarray(Image.open(mod_root / art["line"]["file"]))[..., 3] if "line" in art else None
    if strip is not None:
        def edge(m, side):
            t = strip[:, m * 64:(m + 1) * 64]
            return {"N": t[0, 24:40], "E": t[24:40, 63], "S": t[63, 24:40], "W": t[24:40, 0]}[side].max() > 0
        ok = all(edge(m, s) == bool(m & b) for m in range(16) for s, b in (("N", 1), ("E", 2), ("S", 4), ("W", 8)))
        check("each line shape reaches exactly the edges of its neighbours", ok)
    print(f"selftest mod root: {mod_root}")
    if not a.keep:
        shutil.rmtree(root)
    print(f"RESULT: {'OK' if all(checks) else 'FAIL'}")
    return 0 if all(checks) else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("process")
    p.add_argument("--sheets", default="")
    p.add_argument("--mod-root", type=Path, default=MOD_SRC)
    p.add_argument("--inbox", type=Path, default=None)
    i = sub.add_parser("index")
    i.add_argument("--mod-root", type=Path, default=MOD_SRC)
    t = sub.add_parser("selftest")
    t.add_argument("--keep", action="store_true")
    a = ap.parse_args()
    cfg = config()
    if a.cmd == "process":
        inbox = a.inbox or Path(os.environ.get(cfg["inbox_env"], ROOT / cfg["inbox_default"]))
        only = {s.strip().upper() for s in a.sheets.split(",") if s.strip()} or None
        return process(inbox, a.mod_root, only, cfg)
    if a.cmd == "index":
        art = write_index(a.mod_root, cfg)
        print(f"art.lua: {sum(len(v) if isinstance(v, dict) else 1 for v in art.values())} entries")
        return 0
    return cmd_selftest(a)


if __name__ == "__main__":
    sys.exit(main())
