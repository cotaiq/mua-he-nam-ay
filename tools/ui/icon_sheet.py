"""tools/ui/icon_sheet.py — reference crop next to each extracted HUD icon
(on the HUD's dark teal) → artifacts/ui/extracted_sheet2.png."""
import json
from PIL import Image
ref = Image.open("artifacts/ui/hud_ref.png").convert("RGB")
lay = json.load(open("assets/ui/hud/layout.json"))
names = ["gift","shop","bag","bell","menu","trophy","people","pin","swords","book","bag_small","pause","coin","heart","warn","sun"]
S = 1280/1672
cell = 200
sheet = Image.new("RGB", (cell*8, cell*4), (14,40,52))
for i,n in enumerate(names):
    r = lay[n]["rect"]
    box = tuple(int(round(v)) for v in (r[0]/S, r[1]/S, (r[0]+r[2])/S, (r[1]+r[3])/S))
    c = ref.crop(box)
    k = min(180/c.width, 180/c.height)
    c = c.resize((int(c.width*k), int(c.height*k)), Image.NEAREST)
    im = Image.open(f"assets/ui/hud/{n}.png").convert("RGBA").resize(c.size, Image.LANCZOS)
    col, row = (i % 4)*2, (i//4)
    sheet.paste(c, (col*cell+10, row*cell+10))
    bg = Image.new("RGBA", c.size, (14,40,52,255)); bg.alpha_composite(im)
    sheet.paste(bg.convert("RGB"), ((col+1)*cell+10, row*cell+10))
sheet.save("artifacts/ui/extracted_sheet2.png")
