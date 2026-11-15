"""W1.3 buoc 1: chuyen texture 3D sang VRAM Compressed (compress/mode=2).

ERRATUM: ASSET-OPT.md §3 ghi mode=3 — SAI. Godot 4.7.2: 2=VRAM Compressed,
3=VRAM Uncompressed (RGBA raw). Bang chung: file *.astc.ctex trong repo deu
co compress/mode=2 + vram_texture:true.

Mac dinh DRY-RUN (chi in mapping + ghi CSV). --apply de ghi that.
Sau khi apply: chay Godot --headless --import roi lai gate (ParseCheck/run_tests).
"""
import argparse, csv, pathlib, re, sys

GAME = pathlib.Path(r"D:\game")
# artifacts/ is gitignored AND outside Godot's import scan: mapping CSVs must not
# land inside the project (Godot imports .csv as translations).
OUT_CSV = pathlib.Path(r"D:\game\artifacts\asset_opt") / "step1_mapping.csv"

SKIP_PARTS = (".godot", "android\\build", "addons", "tests", "artifacts", "docs")
# UI/2D: giu nguyen
UI_PARTS = ("ui\\icons", "ui\\menu", "assets\\ui\\", "assets\\hud\\")


def classify(rel: str) -> str:
    p = rel.replace("/", "\\").lower() + "\\"
    for u in UI_PARTS:
        if u in p:
            return "UI"
    if p.startswith("ui\\"):
        return "UI"
    if p.startswith("assets\\"):
        return "3D"
    return "SKIP"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true", help="ghi .import that (mặc định dry-run)")
    args = ap.parse_args()

    changed, skipped_ui, already, rows = [], [], [], []
    for f in GAME.rglob("*.import"):
        rel = str(f.relative_to(GAME))
        if any(s in rel for s in SKIP_PARTS):
            continue
        text = f.read_text(encoding="utf-8", errors="replace")
        if 'importer="texture"' not in text:
            continue
        group = classify(rel)
        m = re.search(r"compress/mode=(\d+)", text)
        mode = m.group(1) if m else None
        if group == "UI":
            skipped_ui.append(rel)
            continue
        if group != "3D":
            continue
        if mode == "2":
            already.append(rel)
            continue
        new = re.sub(r"compress/mode=\d+", "compress/mode=2", text) if m else (
            text.replace("[params]\n", "[params]\n\ncompress/mode=2\n", 1))
        # detect_3d khong kich hoat khi load runtime (_load_packed) → ep compress_to=1
        if "detect_3d/compress_to=" not in new:
            new = new.rstrip("\n") + "\ndetect_3d/compress_to=1\n"
        rows.append((rel, mode or "none", "2"))
        if args.apply:
            f.write_text(new, encoding="utf-8", newline="\n")
        changed.append(rel)

    print(f"3D texture can chuyen -> mode=2: {len(changed)}")
    print(f"3D texture da o mode=2 (bo qua): {len(already)}")
    print(f"UI/2D giu nguyen: {len(skipped_ui)}")
    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
    mode = "APPLY" if args.apply else "DRY-RUN"
    print(f"Che do: {mode}")

    with OUT_CSV.open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["file", "mode_cu", "mode_moi"])
        w.writerows(rows)
    print(f"Mapping: {OUT_CSV}")

    if not args.apply and changed:
        print("Chay lai voi --apply de ghi that.")


if __name__ == "__main__":
    sys.exit(main())
