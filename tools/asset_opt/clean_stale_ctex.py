"""W1.3 buoc 2: don cache variant cu (astc/bptc) sau khi high_quality=false.
Chi xoa file .ctex trong .godot/imported KHONG duoc bat ky .import nao tham chieu
(dest_files), ke ca android\\build. Scn/mp3str/etc giu nguyen.
Mac dinh DRY-RUN; --apply de xoa that.
"""
import pathlib, re, sys

GAME = pathlib.Path(r"D:\game")
IMP = GAME / ".godot" / "imported"

referenced = set()
for f in GAME.rglob("*.import"):
    text = f.read_text(encoding="utf-8", errors="replace")
    for m in re.finditer(r'"res://(\.godot/imported/[^"]+)"', text):
        referenced.add(m.group(1))

apply = "--apply" in sys.argv
freed = 0
count = 0
for p in IMP.rglob("*.ctex"):
    rel = ".godot/imported/" + p.name
    if rel in referenced:
        continue
    freed += p.stat().st_size
    count += 1
    if apply:
        p.unlink()

print(f"ctex moc coi: {count} file, {freed/1e6:.1f} MB — che do {'APPLY' if apply else 'DRY-RUN'}")
if not apply and count:
    print("Chay lai voi --apply de xoa that.")
