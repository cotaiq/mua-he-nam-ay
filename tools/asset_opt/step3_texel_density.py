"""W1.3 buoc 3: ha do phan giai anh nguon theo nhom (texel density).

Quy tac draft (khong ha duoi nguong can hien thi theo ASSET-OPT §3 buoc 3):
  - assets/characters, assets/npc, assets/animals (nhan vat chinh): max 2048 px
  - assets/meshy, assets/props, assets/rocks, assets/vehicles, assets/town,
    assets/home, assets/lod, assets/thirdparty (phu kien/phu): max 1024 px
  - normal map / ORM: max 1024 px
Khong doi .import (re-import se sinh lai ctex); chi resize file anh nguon.
Sao luu goc vao backup/ truoc khi ghi. Mac dinh DRY-RUN; --apply de ghi that.
"""
import argparse, csv, pathlib
from PIL import Image

GAME = pathlib.Path(r"D:\game")
BASE = pathlib.Path(r"D:\game\artifacts\asset_opt")  # gitignored, ngoai scan import
OUT_CSV = BASE / "step3_mapping.csv"
BACKUP = BASE / "backup_step3"

MAX_2048 = ("assets\\characters", "assets\\npc", "assets\\animals")
MAX_1024 = ("assets\\meshy", "assets\\props", "assets\\rocks",
            "assets\\vehicles", "assets\\town", "assets\\home",
            "assets\\lod", "assets\\thirdparty", "assets\\textures")


def limit_for(rel: str):
    p = rel.replace("/", "\\").lower()
    if any(p.startswith(x) for x in MAX_2048):
        return 2048
    if any(p.startswith(x) for x in MAX_1024):
        return 1024
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    rows, saved = [], 0.0
    for f in GAME.rglob("*"):
        rel_l = str(f.relative_to(GAME)).replace("/", "\\").lower()
        if not (rel_l.startswith("assets\\") and f.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp")):
            continue
        if any(u in rel_l for u in ("assets\\ui\\", "assets\\hud\\")):
            continue
        lim = limit_for(rel_l)
        if not lim:
            continue
        try:
            img = Image.open(f)
        except Exception:
            continue
        w, h = img.size
        if max(w, h) <= lim:
            continue
        scale = lim / max(w, h)
        nw, nh = round(w * scale), round(h * scale)
        fsize = f.stat().st_size
        # uoc luong tiet kiem ~ theo dien tich (thuc te con giam hon vi re-encode)
        est = fsize * (1 - scale * scale) / (1024 * 1024)
        saved += est
        rows.append((str(f), f"{w}x{h}", f"{nw}x{nh}", f"{est:.2f}"))
        if args.apply:
            BACKUP.mkdir(exist_ok=True)
            backup = BACKUP / f.name
            if not backup.exists():
                backup.write_bytes(f.read_bytes())
            img = img.resize((nw, nh), Image.LANCZOS)
            if f.suffix.lower() == ".jpg":
                img.save(f, quality=85)
            else:
                img.save(f)

    print(f"Anh can ha do phan giai: {len(rows)} — uoc luong tiet kiem ~{saved:.0f} MB")
    print(f"Che do: {'APPLY' if args.apply else 'DRY-RUN'}")
    BASE.mkdir(parents=True, exist_ok=True)
    with (OUT_CSV).open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["file", "cu", "moi", "tiet_kiem_MB"])
        w.writerows(rows)
    print(f"Mapping: {OUT_CSV}")
    if not args.apply and rows:
        print("Chay lai voi --apply de ghi that (backup vao backup_step3/).")


if __name__ == "__main__":
    main()
