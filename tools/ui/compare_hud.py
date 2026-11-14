"""tools/ui/compare_hud.py <capture.png> — the reference HUD picture next to a
capture (downscaled to 1672 x 940): per region, reference on top, capture under
it, at 2x → artifacts/ui/cmp_<region>.png; plus a 50/50 onion skin of the whole
frame (artifacts/ui/cmp_onion.png)."""
import sys
from PIL import Image
REF = "artifacts/ui/hud_ref.png"
REGIONS = {"tl": (10, 10, 460, 125), "tr": (1270, 15, 1672, 240), "left": (10, 200, 110, 440),
           "bl": (20, 670, 220, 910), "bar": (525, 840, 1065, 912), "skills": (1300, 570, 1672, 920)}
cap = Image.open(sys.argv[1]).convert("RGB").resize((1672, 940), Image.LANCZOS)
ref = Image.open(REF).convert("RGB")
for name, box in REGIONS.items():
    a, b = ref.crop(box), cap.crop(box)
    k = 2
    out = Image.new("RGB", (a.width * k, a.height * k * 2 + 6), (255, 0, 255))
    out.paste(a.resize((a.width * k, a.height * k), Image.LANCZOS), (0, 0))
    out.paste(b.resize((b.width * k, b.height * k), Image.LANCZOS), (0, a.height * k + 6))
    out.save("artifacts/ui/cmp_%s.png" % name)
Image.blend(ref, cap, 0.5).save("artifacts/ui/cmp_onion.png")
