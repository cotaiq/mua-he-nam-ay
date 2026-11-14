"""Vehicles, buildings and furniture made by Meshy (the 2026-10-25 pass): a
design picture (text-to-image, nano-banana-2, 6 credits) then a textured,
remeshed model (image-to-3d, 30 credits), like tools/meshy_props.py.

    python tools/meshy_assets.py [group|name ...]   (default: everything below)

Groups: vehicles, town, village, home, school. Writes artifacts/meshy_assets/
<name>.png (the picture) and assets/meshy/<group>/<name>.glb. A model whose glb
exists is skipped; task ids are kept in artifacts/meshy_assets/tasks.json so a
rerun picks up running tasks instead of paying again. At most 8 tasks run at
once (Meshy's queue holds 10). The key comes from MESHY_API_KEY and is never
printed. Designs are original (no brands or real logos): the repo is public.
"""
import json
import sys
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from meshy_props import call  # noqa: E402  (the same key lookup and HTTP call)

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "artifacts/meshy_assets"
OUT = ROOT / "assets/meshy"

VIEW_VEHICLE = ("three-quarter front view from slightly above, the whole vehicle visible with all wheels, "
                "realistic photographic game asset, clean but lived-in, plain light grey background, soft even light, "
                "no people, no driver, no text, no logos, no number plate text")
VIEW_BUILDING = ("three-quarter view from the street, the whole building visible from ground to roof, "
                 "realistic photographic game asset, plain light grey background, soft even daylight, "
                 "no people, no vehicles, no trees in front, no readable text, no logos")
VIEW_OBJECT = ("single object, three-quarter view, the whole object visible, realistic photographic game asset, "
               "plain light grey background, soft even light, no people, no text, no logos")

# group: {name: (prompt, target polycount)}
ASSETS = {
    "vehicles": {
        "train_loco": ("a long Vietnamese mainline diesel-electric locomotive of the 1990s, boxy cab at each end, "
                       "dark blue body with a wide yellow and white band, roof radiator grilles, two three-axle bogies, "
                       "metre-gauge railway, seen from the side at a slight angle", 30000),
        "train_coach_a": ("a Vietnamese passenger railway coach, long body with a row of square windows, light blue body "
                          "with a white stripe under the windows, grey curved roof, doors at both ends, two bogies, "
                          "metre-gauge, seen from the side at a slight angle", 24000),
        "train_coach_b": ("a Vietnamese sleeper railway coach, long body with paired windows, cream upper half and red lower "
                          "half, grey roof with ventilators, doors at both ends, two bogies, metre-gauge, seen from the side "
                          "at a slight angle", 24000),
        "moto_underbone": ("a 1990s Asian underbone motorbike (moped) in maroon, chrome front fender, long black seat, "
                           "rear chrome rack, upright handlebar with round headlight, kick start", 16000),
        "moto_cub": ("a small classic step-through motorbike in pastel cream and red, leg shield, round headlamp, "
                     "single seat with a rear carrier", 14000),
        "moto_scooter": ("a modern Asian automatic scooter in pearl white with grey panels, flat floorboard, "
                         "under-seat storage, small wheels", 16000),
        "minsk": ("an old two-stroke traffic police motorcycle of the 1980s, olive green tank and fenders, "
                  "two white plastic panniers on the back, round headlight, wire-spoked wheels, single exhaust", 18000),
        "bicycle": ("a classic black steel city bicycle with a diamond frame, upright handlebar with grips and a bell, "
                    "sprung leather saddle, chrome rear rack, mudguards, chain guard, 28 inch spoked wheels", 14000),
        "sedan": ("a small 1990s four-door compact sedan car in white, slightly faded paint, chrome bumpers", 20000),
        "jeep": ("an old open-top military utility jeep in olive drab green, canvas roof folded back, spare wheel at the back", 20000),
        "truck": ("an old medium cargo truck with a blue cab and a wooden-sided cargo bed with a tarpaulin, dual rear wheels", 22000),
        "bus": ("a Vietnamese intercity bus of the 2000s, white body with green and yellow stripes, large side windows, "
                "luggage doors under the floor, two axles", 26000),
        "basket_boat": ("a round Vietnamese basket boat (thung chai) woven from bamboo and sealed with black tar, "
                        "a wooden cross bench and a short oar inside", 8000),
        "fishing_boat": ("a small wooden Vietnamese fishing boat painted bright blue with red trim and a painted eye "
                         "on the bow, a small wheelhouse, nets piled on deck", 20000),
    },
    "town": {
        "shop_2f_yellow": ("a narrow two-storey Vietnamese tube house shop (nha ong), 4 m wide, mustard yellow plaster, "
                           "a grocery shop with a rolled-up metal shutter on the ground floor, a small balcony with an iron "
                           "railing and potted plants upstairs, flat roof with a water tank", 9000),
        "shop_3f_mint": ("a narrow three-storey Vietnamese tube house, 4 m wide, mint green plaster, a cafe with a striped "
                         "awning on the ground floor, two balconies with iron railings, flat roof terrace", 10000),
        "shop_4f_pink": ("a narrow four-storey Vietnamese tube house, 4.5 m wide, pale pink plaster with white trim, "
                         "a phone shop downstairs with a glass front, balconies with louvred doors, small sloped tile roof on top", 10000),
        "shop_3f_white": ("a narrow three-storey Vietnamese tube house, 5 m wide, white walls, a red tiled pitched roof "
                          "facing the street, a tailor shop with wooden folding doors downstairs, flower boxes on the balconies", 10000),
        "shop_5f_tall": ("a very narrow five-storey Vietnamese tube house, 3.5 m wide, light blue plaster with stains, "
                         "balconies with laundry, air conditioner units, a motorbike repair shop on the ground floor", 11000),
        "shop_2f_old": ("an old two-storey French colonial style shophouse in Vietnam, ochre plaster, green wooden shutters, "
                        "arched windows, a pharmacy downstairs with wooden doors, weathered roof tiles", 10000),
        "shop_3f_glass": ("a newer three-storey Vietnamese tube house, 5 m wide, grey and white facade with large glass "
                          "windows and a stainless steel railing, a bakery downstairs", 10000),
        "shop_2f_market": ("a two-storey Vietnamese tube house, 4 m wide, faded orange plaster, a noodle soup shop downstairs "
                           "with low plastic stools stacked by the door and a canvas awning, iron grille balcony", 10000),
        "shop_3f_flower": ("a three-storey Vietnamese tube house, 4 m wide, cream walls covered with bougainvillea flowers "
                           "on the balconies, a flower shop downstairs", 11000),
        "shop_4f_hotel": ("a narrow four-storey Vietnamese mini hotel (nha nghi), 5 m wide, white and blue facade, "
                          "a vertical blank sign board, glass entrance door, small balconies", 11000),
        "tower_office": ("a ten-storey office building in a Vietnamese provincial city, beige concrete with horizontal "
                         "bands of blue glass windows, flat roof with machinery", 12000),
        "tower_apartment": ("a five-storey old Soviet-era apartment block in Hanoi (khu tap the), grey weathered concrete, "
                            "many small balconies enclosed with iron cages, laundry and plants", 14000),
        "tower_hotel": ("an eight-storey hotel tower in a Vietnamese seaside city, white walls with teal balconies, "
                        "glass lobby on the ground floor, rooftop sign frame without text", 12000),
        "tower_modern": ("a twelve-storey modern glass office tower, dark blue reflective glass curtain wall with white frames", 10000),
    },
    "village": {
        "village_tile_3bay": ("a traditional northern Vietnamese village house with three bays (nha ba gian), brick walls, "
                              "a red clay tile roof with curved ridge ends, a wooden front veranda with four columns, "
                              "wooden doors, a brick courtyard step", 16000),
        "village_thatch": ("a small rural northern Vietnamese house with a thick rice straw thatched roof, mud and bamboo "
                           "walls, a low wooden door, a bamboo veranda", 14000),
        "village_flat_1f": ("a single-storey rural Vietnamese house of the 1990s with a flat concrete roof and a front "
                            "parapet, pale yellow plaster, blue wooden doors and windows with iron bars", 12000),
        "village_2f": ("a two-storey rural Vietnamese house in a village, white and light green plaster, a red tile pitched "
                       "roof, a balcony with a balustrade over the front porch", 15000),
        "village_veranda": ("a rural Vietnamese house with a long tiled veranda roof on slim wooden posts in front, ochre walls, "
                            "a grey tile main roof, wooden shutters", 15000),
        "village_barn": ("a rural Vietnamese barn and buffalo shed, brick lower walls, wooden plank upper walls, "
                         "corrugated metal roof, open front with a rope tether", 12000),
        "village_kitchen": ("a small separate rural Vietnamese kitchen hut, brick walls blackened by smoke, a low tile roof, "
                            "firewood stacked by the open door", 10000),
        "village_shrine": ("a small Vietnamese village communal shrine (mieu), red tile roof with curled ridge and a dragon "
                           "pair on top, yellow walls, a stone incense burner in front", 14000),
    },
    "home": {
        "bed_wood": ("a carved dark wooden double bed with a white mosquito net hung over it, flower patterned blanket "
                     "and pillows, northern Vietnamese style", 8000),
        "wardrobe": ("a tall two-door dark wooden wardrobe with carved panels and a mirror on one door", 5000),
        "altar": ("a Vietnamese ancestor altar: a tall dark lacquered wooden cabinet with gold carvings, an incense bowl, "
                  "candle sticks, a fruit plate and framed photos without faces visible", 8000),
        "tea_set": ("a Vietnamese carved wooden living room set: a long wooden sofa bench (truong ky), two armchairs and "
                    "a low tea table with a tea pot and cups", 10000),
        "tv_cabinet": ("an old CRT television on a low wooden cabinet with sliding doors and a lace cloth, 1990s Vietnam", 6000),
        "dining_set": ("a round wooden dining table with four wooden chairs, a cloth cover over food dishes on the table", 8000),
        "kitchen_counter": ("a tiled Vietnamese home kitchen counter with a two-burner gas stove, a pot, a sink, "
                            "and shelves with bowls", 9000),
        "study_desk": ("a child's wooden study desk with a chair, a green desk lamp, school books and a pencil holder", 6000),
        "bookshelf": ("a tall wooden bookshelf filled with books, a globe and a few toys", 7000),
        "plank_bed": ("a Vietnamese wooden plank bed platform (phan go) with a woven rattan mat on top", 4000),
        "fridge_fan": ("a small white refrigerator next to an old standing electric fan", 5000),
        "bonsai_pots": ("a group of three glazed ceramic pots with a bonsai tree, an orchid and a small kumquat tree", 7000),
    },
    "school": {
        "school_desk_pair": ("a Vietnamese primary school double desk with an attached bench, wooden top and green painted "
                             "steel frame, slightly worn", 4000),
        "teacher_desk": ("a teacher's wooden desk with a matching chair, an attendance book, chalk box and a small vase of flowers", 5000),
        "blackboard": ("a large green chalkboard on a wooden frame with a chalk tray, mounted on a wall panel, "
                       "a few faint chalk marks but no readable text", 3000),
        "class_cabinet": ("a classroom wooden cabinet with glass doors holding books, a globe and a model skeleton on top", 6000),
    },
    "chest": {
        "treasure_chest": ("an old closed antique wooden treasure chest, dark carved teak wood with an aged patina, "
                           "brass corner fittings and a large ornate brass hasp lock on the front, two iron side "
                           "handles, a curved lid with brass hinges along the back, standing on four small wooden feet", 9000),
    },
}

STYLE = {"vehicles": VIEW_VEHICLE, "town": VIEW_BUILDING, "village": VIEW_BUILDING, "home": VIEW_OBJECT, "school": VIEW_OBJECT, "chest": VIEW_OBJECT}


def load_tasks() -> dict:
    p = ART / "tasks.json"
    return json.loads(p.read_text()) if p.exists() else {}


def save_tasks(t: dict) -> None:
    (ART / "tasks.json").write_text(json.dumps(t, indent=1))


def main():
    picks = sys.argv[1:] or list(ASSETS)
    todo_all = []
    for g, items in ASSETS.items():
        for n in items:
            if g in picks or n in picks:
                todo_all.append((g, n))
    ART.mkdir(parents=True, exist_ok=True)
    tasks = load_tasks()
    out = lambda g, n: OUT / g / (n + ".glb")
    todo = [(g, n) for g, n in todo_all if not out(g, n).exists()]
    print("to make:", len(todo))
    while todo:
        busy = sum(1 for g, n in todo if tasks.get(n, {}).get("stage") in ("image", "model"))
        for g, n in todo:
            st = tasks.setdefault(n, {})
            prompt, poly = ASSETS[g][n]
            if not st.get("stage") and busy < 8:
                r = call("text-to-image", {"ai_model": "nano-banana-2", "prompt": prompt + ". " + STYLE[g], "aspect_ratio": "1:1"})
                if "result" not in r:
                    print(n, "text-to-image refused:", r, flush=True)
                    st["stage"] = "failed"
                    continue
                st.update(stage="image", image_task=r["result"], group=g)
                busy += 1
                print(n, "picture task", r["result"], flush=True)
            elif st.get("stage") == "image":
                r = call("text-to-image/" + st["image_task"])
                if r.get("status") == "SUCCEEDED":
                    url = r["image_urls"][0]
                    urllib.request.urlretrieve(url, ART / (n + ".png"))
                    m = call("image-to-3d", {"image_url": url, "ai_model": "latest", "should_texture": True,
                                              "should_remesh": True, "target_polycount": poly, "enable_pbr": False})
                    if "result" not in m:
                        print(n, "image-to-3d refused:", m, flush=True)
                        st["stage"] = "failed"
                        continue
                    st.update(stage="model", model_task=m["result"])
                    print(n, "model task", m["result"], flush=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "picture", r.get("status"), r.get("task_error"), flush=True)
                    st["stage"] = "failed"
            elif st.get("stage") == "model":
                r = call("image-to-3d/" + st["model_task"])
                if r.get("status") == "SUCCEEDED":
                    (OUT / g).mkdir(parents=True, exist_ok=True)
                    urllib.request.urlretrieve(r["model_urls"]["glb"], out(g, n))
                    st["stage"] = "done"
                    print(n, "glb", out(g, n).stat().st_size // 1024, "KB", flush=True)
                elif r.get("status") in ("FAILED", "CANCELED"):
                    print(n, "model", r.get("status"), r.get("task_error"), flush=True)
                    st["stage"] = "failed"
        save_tasks(tasks)
        todo = [(g, n) for g, n in todo if tasks.get(n, {}).get("stage") not in ("done", "failed")]
        if todo:
            time.sleep(15)
    print("done:", sum(1 for g, n in todo_all if out(g, n).exists()), "of", len(todo_all), flush=True)
    print("failed:", [n for g, n in todo_all if tasks.get(n, {}).get("stage") == "failed"], flush=True)


if __name__ == "__main__":
    main()
