"""Moves game/life/*.gd into domain subfolders and rewrites every
res://game/life/<Name>.gd reference across the repo.

    python tools/regroup_life.py --check   # dry run: prints the plan, writes nothing
    python tools/regroup_life.py           # move files + rewrite references

Each .gd moves with its .gd.uid companion. References are rewritten in all
*.gd / *.tscn / *.tres / *.gdshader files outside .superpowers/artifacts.
"""

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LIFE = ROOT / "game" / "life"
SKIP_DIRS = {".superpowers", "artifacts", "graphify-out", ".git", ".godot", "baked"}

MOVES = {
    # npc — dân làng, lịch sinh hoạt, điều hướng, thân thiện, IK
    "npc": ["NpcLife", "NpcSchedule", "VillageNav", "Affinity", "FootIK"],
    # school — lớp học, sửa trường, ngân hàng bài, bảng bài, sân bóng + cú sút
    "school": ["SchoolDay", "SchoolFix", "LessonBank", "LessonPanel", "FootballField", "KickPose"],
    # activities — câu cá, bắn cung, bắt chuột, đua
    "activities": ["Fishing", "FishingHUD", "FishingRules", "Archery", "ArrowRules",
                   "BowAimModifier", "BowAnimations", "RatHunt", "RatRules",
                   "Races", "RaceRules", "RaceHUD"],
    # farm — vườn nhà em
    "farm": ["Farming", "FarmRules", "CropMeshes"],
    # shops — chợ, túi đồ, giá, hom/treasure rules
    "shops": ["Shops", "ShopPanel", "Prices", "Items", "Inventory", "BagPage",
              "ChestPanel", "TreasureRules"],
    # vehicles — xe bus, xe máy, xe đạp
    "vehicles": ["Vehicles", "VehicleMeshes", "VehicleRules", "Bicycle", "BikePose", "BikeRules"],
    # village — nhà, dinh thự, cầu, nghề làng, đèn, cờ, biển, collider, ground cover, công an
    "village": ["Home", "HouseBuilder", "Manor", "Bridges", "VillageJobs", "JobRules",
                "VillageLamps", "VillageFlags", "WorldSigns", "PropColliders",
                "GroundCover", "Police"],
}
# stay at game/life/: GameClock, Tools, HeldToolModifier, WolfRules, HeldToolMeshes

SCAN_EXT = {".gd", ".tscn", ".tres", ".scn", ".gdshader", ".gdshaderinc"}


def mapping() -> dict:
    return {name: "game/life/%s/%s.gd" % (sub, name)
            for sub, names in MOVES.items() for name in names}


def plan():
    m = mapping()
    missing = [n for n in m if not (LIFE / (n + ".gd")).exists()]
    stray = sorted(p.stem for p in LIFE.glob("*.gd") if p.stem not in m)
    return m, missing, stray


def rewrite(path: Path, m: dict) -> int:
    text = path.read_text(encoding="utf-8", errors="replace")
    hits = 0

    def repl(mm: re.Match) -> str:
        nonlocal hits
        name = mm.group(1)
        if name in m:
            hits += 1
            return '"res://%s"' % m[name]
        return mm.group(0)

    out = re.sub(r'"res://game/life/([A-Za-z_]\w*)\.gd"', repl, text)
    if hits:
        path.write_text(out, encoding="utf-8")
    return hits


def main() -> None:
    check = "--check" in sys.argv
    m, missing, stray = plan()
    if missing:
        print("MISSING sources:", ", ".join(missing))
    print("Stay at game/life/: %s" % ", ".join(stray))
    for sub, names in MOVES.items():
        for n in names:
            if n in missing:
                continue
            print("  game/life/%s.gd -> game/life/%s/%s.gd" % (n, sub, n))
    if check:
        return
    # move first
    for sub, names in MOVES.items():
        (LIFE / sub).mkdir(exist_ok=True)
        for n in names:
            src = LIFE / (n + ".gd")
            if not src.exists():
                continue
            shutil.move(str(src), str(LIFE / sub / (n + ".gd")))
            uid = src.with_suffix(".gd.uid")
            if uid.exists():
                shutil.move(str(uid), str(LIFE / sub / (n + ".gd.uid")))
    # rewrite references everywhere (after the move so nothing rewrites itself mid-flight)
    total = 0
    for p in ROOT.rglob("*"):
        if not p.is_file() or p.suffix not in SCAN_EXT:
            continue
        if any(part in SKIP_DIRS or part.startswith(".") for part in p.relative_to(ROOT).parts[:-1]):
            continue
        total += rewrite(p, m)
    print("rewrote %d references" % total)


if __name__ == "__main__":
    main()
