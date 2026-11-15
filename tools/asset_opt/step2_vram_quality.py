"""W1.3 buoc 2: compress/high_quality=false cho texture 3D dang VRAM.

ERRATUM (do lai theo source Godot 4.7 resource_importer_texture.cpp):
high_quality KHONG chon block ASTC 6x6 — no chon DINH DANG:
  high_quality=true  -> mobile: ASTC (luon 4x4, 8bpp), desktop: BPTC
  high_quality=false -> mobile: ETC2 (RGB 4bpp / RGBA 8bpp), desktop: S3TC
Ky vong do that (buoc 2): mobile variants 978,8 MB astc + 235,3 MB etc2
-> 722,5 MB etc2 => get-size 1.727.899.956 -> 1.253.850.297 (-474 MB).
Mac dinh DRY-RUN; --apply de ghi that. Chi danh cho group 3D (UI giu nguyen).
Sau apply + re-import: chay clean_stale_ctex.py --apply de don variant cu.
"""
import argparse, csv, pathlib, sys

GAME = pathlib.Path(r"D:\game")
OUT_CSV = pathlib.Path(r"D:\game\artifacts\asset_opt") / "step2_mapping.csv"
SKIP_PARTS = (".godot", "android\\build", "addons", "tests", "artifacts", "docs")
UI_PARTS = ("ui\\", "assets\\ui\\", "assets\\hud\\")


def is_3d(rel: str) -> bool:
    p = rel.replace("/", "\\").lower()
    return not any(u in p for u in UI_PARTS) and p.startswith("assets\\")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    changed, rows = [], []
    for f in GAME.rglob("*.import"):
        rel = str(f.relative_to(GAME))
        if any(s in rel for s in SKIP_PARTS) or not is_3d(rel):
            continue
        text = f.read_text(encoding="utf-8", errors="replace")
        if 'importer="texture"' not in text or "compress/mode=2" not in text:
            continue
        if "compress/high_quality=true" not in text:
            continue
        new = text.replace("compress/high_quality=true", "compress/high_quality=false")
        rows.append((rel,))
        if args.apply:
            f.write_text(new, encoding="utf-8", newline="\n")
        changed.append(rel)

    print(f"Texture 3D VRAM can ha high_quality: {len(changed)}")
    print(f"Che do: {'APPLY' if args.apply else 'DRY-RUN'}")
    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
    with OUT_CSV.open("w", newline="", encoding="utf-8") as fh:
        csv.writer(fh).writerows([("file",)] + rows)
    print(f"Mapping: {OUT_CSV}")
    if not args.apply and changed:
        print("Chay lai voi --apply de ghi that.")


if __name__ == "__main__":
    sys.exit(main())
