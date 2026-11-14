#!/usr/bin/env python3
"""Fetch CC0 terrain assets for the Outer World from Poly Haven and ambientCG.

Downloads 2K PBR textures for the 11 world-terrain layers (see the terrain
material contract in task-3-brief.md), 8-12 scanned rock/boulder glTF models
(1K textures), and probes Poly Haven for any CC0 tropical tree/palm models.

Sources (both official, public, CC0, https-only):
  - Poly Haven API:  https://api.polyhaven.com/assets, /files/<id>
  - ambientCG API:   https://ambientcg.com/api/v2/full_json

Usage:
  python tools/fetch_world_assets.py            # fetch everything
  python tools/fetch_world_assets.py --probe-only  # just print the tree/palm search results

Writes files under assets/thirdparty/{polyhaven,ambientcg}/ and
(re)writes assets/thirdparty/CREDITS_world.md. Hard-caps total
downloaded bytes at ~800 MB (BUDGET_BYTES below); stops and reports if a
download would exceed it.
"""
import json
import os
import shutil
import struct
import sys
import time
import zipfile
import urllib.request
import urllib.error

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GP = ROOT  # the Godot project is the repo root
PH_TEX_DIR = os.path.join(GP, "assets", "thirdparty", "polyhaven", "textures")
PH_ROCK_DIR = os.path.join(GP, "assets", "thirdparty", "polyhaven", "rocks")
ACG_TEX_DIR = os.path.join(GP, "assets", "thirdparty", "ambientcg", "textures")
CREDITS_PATH = os.path.join(GP, "assets", "thirdparty", "CREDITS_world.md")

BUDGET_BYTES = 800 * 1024 * 1024
UA = "outer-world-fetch/1.0 (CC0 asset fetch script; contact via repo)"

# ---------------------------------------------------------------------------
# Layer order from the terrain material contract (task-3-brief.md). Each
# entry maps a layer to a Poly Haven texture asset id, EXCEPT layer 9 (cliff
# rock 2) which comes from ambientCG for visual variety between the two rock
# layers.
#
# Layer 2 was originally cliff_side, and layer 9 was ambientCG's Rock064:
# both are naturally-lit *sedimentary/dry-stone-wall* photo scans whose
# regular horizontal courses read as man-made masonry at terrain scale, not
# natural rock. Replaced with marble_cliff_05 (irregular fractured granite,
# no coursing) and Rock062 (jagged, mossy, irregular fracture) -- checked by
# eye against their Poly Haven / ambientCG preview thumbnails first.
POLYHAVEN_LAYERS = [
    (0, "grass", "leafy_grass"),
    (1, "dirt", "dirt_floor"),
    (2, "rock", "marble_cliff_05"),
    (3, "sand_dry", "aerial_sand"),
    (4, "sand_wet", "damp_beach_sand"),
    (5, "paddy_mud", "brown_mud_02"),
    (6, "asphalt", "asphalt_02"),
    (7, "dirt_road", "red_dirt_mud_01"),
    (8, "forest_floor", "forrest_ground_01"),
    (10, "gravel", "bicolour_gravel"),
]
# Poly Haven map keys we want, in priority order per map "slot".
PH_MAP_SLOTS = {
    "diffuse": ["Diffuse"],
    "normal": ["nor_gl"],
    "rough": ["Rough"],
    "ao": ["AO"],
    "disp": ["Displacement"],
}

AMBIENTCG_LAYERS = [
    (9, "cliff_rock_2", "Rock062"),
]

ROCK_MODELS = [
    "boulder_01",
    "rock_07",
    "rock_09",
    "rock_face_01",
    "rock_face_02",
    "coast_rocks_01",
    "coast_rocks_02",
    "coast_land_rocks_02",
    "coastal_cliff_01",
    "mountainside",
]

# Tree/palm/tropical search terms checked against Poly Haven's model catalog.
# Recorded verbatim in CREDITS_world.md; nothing is downloaded unless it is a
# genuine palm/coconut/casuarina/bamboo/banana match.
TREE_SEARCH_TERMS = ["palm", "coconut", "banana", "bamboo", "casuarina", "areca"]

downloaded_bytes = 0
credits_lines = []


def log(*a):
    print(*a, file=sys.stderr, flush=True)


def http_get(url, retries=3):
    last_err = None
    for attempt in range(retries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=60) as resp:
                return resp.read()
        except urllib.error.URLError as e:
            last_err = e
            time.sleep(1.5 * (attempt + 1))
    raise last_err


def http_get_json(url):
    return json.loads(http_get(url).decode("utf-8"))


def download_file(url, dest_path):
    global downloaded_bytes
    if os.path.exists(dest_path) and os.path.getsize(dest_path) > 0:
        downloaded_bytes += os.path.getsize(dest_path)
        log("  cached", dest_path)
        return
    data = http_get(url)
    if downloaded_bytes + len(data) > BUDGET_BYTES:
        raise RuntimeError(
            "Download budget of %d MB exceeded fetching %s" % (BUDGET_BYTES // (1024 * 1024), url)
        )
    os.makedirs(os.path.dirname(dest_path), exist_ok=True)
    with open(dest_path, "wb") as f:
        f.write(data)
    downloaded_bytes += len(data)
    log("  saved", dest_path, "(%.2f MB)" % (len(data) / 1e6))


def pick_url(files_json, slot, res="2k"):
    for key in PH_MAP_SLOTS[slot]:
        if key in files_json and res in files_json[key]:
            info = files_json[key][res]
            fmt = "jpg" if "jpg" in info else ("png" if "png" in info else next(iter(info)))
            return info[fmt]["url"], info[fmt]["size"]
    return None, 0


def fetch_polyhaven_textures():
    log("== Poly Haven textures ==")
    for index, name, asset_id in POLYHAVEN_LAYERS:
        files_json = http_get_json("https://api.polyhaven.com/files/" + asset_id)
        asset_info = http_get_json("https://api.polyhaven.com/info/" + asset_id)
        out_dir = os.path.join(PH_TEX_DIR, asset_id)
        for slot in ["diffuse", "normal", "rough", "ao", "disp"]:
            url, size = pick_url(files_json, slot, "2k")
            if not url:
                log("  WARN: no 2k %s for %s" % (slot, asset_id))
                continue
            ext = url.rsplit(".", 1)[-1]
            dest = os.path.join(out_dir, "%s_2k_%s.%s" % (asset_id, slot, ext))
            download_file(url, dest)
        credits_lines.append(
            "| %d %s | Poly Haven | [%s](https://polyhaven.com/a/%s) | CC0 1.0 | %s |"
            % (index, name, asset_id, asset_id, asset_info.get("authors", {}))
        )


def fetch_ambientcg_textures():
    log("== ambientCG textures ==")
    global downloaded_bytes
    for index, name, asset_id in AMBIENTCG_LAYERS:
        extract_dir = os.path.join(ACG_TEX_DIR, asset_id)
        already = os.path.isdir(extract_dir) and any(
            f.lower().endswith((".jpg", ".png")) for f in os.listdir(extract_dir)
        )
        if already:
            log("  cached (extracted)", extract_dir)
            credits_lines.append(
                "| %d %s | ambientCG | [%s](https://ambientcg.com/view?id=%s) | CC0 1.0 | ambientCG |"
                % (index, name, asset_id, asset_id)
            )
            continue
        data = http_get_json(
            "https://ambientcg.com/api/v2/full_json?id=%s&include=downloadData" % asset_id
        )
        asset = data["foundAssets"][0]
        folder = next(iter(asset["downloadFolders"].values()))
        downloads = folder["downloadFiletypeCategories"]["zip"]["downloads"]
        pick = next(d for d in downloads if d["attribute"] == "2K-JPG")
        zip_dest = os.path.join(extract_dir, pick["fileName"])
        download_file(pick["downloadLink"], zip_dest)
        with zipfile.ZipFile(zip_dest) as zf:
            zf.extractall(extract_dir)
        os.remove(zip_dest)
        credits_lines.append(
            "| %d %s | ambientCG | [%s](https://ambientcg.com/view?id=%s) | CC0 1.0 | ambientCG |"
            % (index, name, asset_id, asset_id)
        )


def pack_glb(gltf_path, out_path):
    """Pack a .gltf + external .bin + external JPG textures into a single
    .glb, embedding the JPGs AS-IS (no re-encoding). Godot's own GLTFDocument
    re-exports textures as lossless PNG, which bloats a compact JPG-textured
    rock model ~3.5x; this keeps the original byte size."""
    base = os.path.dirname(gltf_path)
    with open(gltf_path, "r", encoding="utf-8") as f:
        doc = json.load(f)

    with open(os.path.join(base, doc["buffers"][0]["uri"]), "rb") as f:
        blob = bytearray(f.read())
    while len(blob) % 4 != 0:
        blob.append(0)

    for img in doc.get("images", []):
        uri = img.pop("uri")
        with open(os.path.join(base, uri), "rb") as f:
            img_bytes = f.read()
        offset = len(blob)
        blob.extend(img_bytes)
        while len(blob) % 4 != 0:
            blob.append(0)
        doc["bufferViews"].append({"buffer": 0, "byteOffset": offset, "byteLength": len(img_bytes)})
        img["bufferView"] = len(doc["bufferViews"]) - 1

    doc["buffers"][0] = {"byteLength": len(blob)}

    json_bytes = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    if len(json_bytes) % 4:
        json_bytes += b" " * (4 - len(json_bytes) % 4)
    bin_bytes = bytes(blob)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
        f.write(struct.pack("<4sII", b"glTF", 2, total_len))
        f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))  # 'JSON'
        f.write(json_bytes)
        f.write(struct.pack("<II", len(bin_bytes), 0x004E4942))  # 'BIN\0'
        f.write(bin_bytes)


def fetch_rock_models():
    log("== Poly Haven rock models (glTF, packed to .glb, 1K textures) ==")
    global downloaded_bytes
    for asset_id in ROCK_MODELS:
        glb_path = os.path.join(PH_ROCK_DIR, asset_id + ".glb")
        if os.path.exists(glb_path):
            downloaded_bytes += os.path.getsize(glb_path)
            log("  cached", glb_path)
            credits_lines.append(
                "| %s (rock model) | Poly Haven | [%s](https://polyhaven.com/a/%s) | CC0 1.0 | glTF packed to .glb, 1K textures |"
                % (asset_id, asset_id, asset_id)
            )
            continue
        files_json = http_get_json("https://api.polyhaven.com/files/" + asset_id)
        gltf_1k = files_json.get("gltf", {}).get("1k")
        if not gltf_1k:
            log("  WARN: no 1k gltf for", asset_id)
            continue
        stage_dir = os.path.join(PH_ROCK_DIR, "_stage_" + asset_id)
        main = gltf_1k["gltf"]
        gltf_path = os.path.join(stage_dir, os.path.basename(main["url"]))
        download_file(main["url"], gltf_path)
        for rel_path, info in main.get("include", {}).items():
            download_file(info["url"], os.path.join(stage_dir, rel_path.replace("/", os.sep)))
        pack_glb(gltf_path, glb_path)
        shutil.rmtree(stage_dir, ignore_errors=True)
        log("  packed", glb_path, "(%.2f MB)" % (os.path.getsize(glb_path) / 1e6))
        credits_lines.append(
            "| %s (rock model) | Poly Haven | [%s](https://polyhaven.com/a/%s) | CC0 1.0 | glTF packed to .glb, 1K textures |"
            % (asset_id, asset_id, asset_id)
        )


def probe_trees():
    log("== Probing Poly Haven models for tropical tree/palm assets ==")
    models = http_get_json("https://api.polyhaven.com/assets?t=models")
    found = {}
    for term in TREE_SEARCH_TERMS:
        for asset_id, info in models.items():
            blob = (info.get("name", "") + " " + " ".join(info.get("tags", []))).lower()
            if term in blob:
                found.setdefault(term, []).append((asset_id, info.get("name")))
    report = ["## Tropical tree / palm search (Poly Haven models, %d total)" % len(models), ""]
    for term in TREE_SEARCH_TERMS:
        matches = found.get(term, [])
        if matches:
            report.append("- **%s**: %s" % (term, ", ".join("%s (%s)" % (n, i) for i, n in matches)))
        else:
            report.append("- **%s**: none found" % term)
    report.append("")
    report.append(
        "No palm, coconut, bamboo, casuarina or areca *tree* models exist on Poly Haven as of this "
        "fetch. The one \"banana\" hit (`bananas`) is a fruit-bowl prop, not a plant/tree. "
        "`island_tree_01/02/03` and `jacaranda_tree` exist (tags: jungle, island, coastal) but their "
        "thumbnails show broadleaf shrub-trees, not palms — not downloaded since they don't match the "
        "requested species. Palm/coconut/casuarina/bamboo/banana trees for the world will need to be "
        "procedurally generated, matching RealismMountains' `_bamboo_mesh` style, per the spec's "
        "fallback note."
    )
    return "\n".join(report)


def write_credits(tree_report):
    lines = []
    lines.append("# World terrain CC0 asset credits")
    lines.append("")
    lines.append("Fetched by `tools/fetch_world_assets.py` for Task 3 of the Outer World plan.")
    lines.append("All assets are CC0 1.0 (public domain) from Poly Haven and ambientCG.")
    lines.append("")
    lines.append("## Terrain layer textures (2K)")
    lines.append("")
    lines.append("| Layer | Source | Asset | Licence | Authors |")
    lines.append("|---|---|---|---|---|")
    lines.extend(l for l in credits_lines if "(rock model)" not in l)
    lines.append("")
    lines.append("## Rock / boulder models (glTF, 1K textures)")
    lines.append("")
    lines.append("| Asset | Source | Page | Licence | Notes |")
    lines.append("|---|---|---|---|---|")
    lines.extend(l for l in credits_lines if "(rock model)" in l)
    lines.append("")
    lines.append(tree_report)
    lines.append("")
    lines.append("## Total downloaded")
    lines.append("")
    lines.append("%.1f MB (budget: 800 MB)" % (downloaded_bytes / 1e6))
    lines.append("")
    os.makedirs(os.path.dirname(CREDITS_PATH), exist_ok=True)
    with open(CREDITS_PATH, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    log("wrote", CREDITS_PATH)


def main():
    probe_only = "--probe-only" in sys.argv
    tree_report = probe_trees()
    if probe_only:
        print(tree_report)
        return
    fetch_polyhaven_textures()
    fetch_ambientcg_textures()
    fetch_rock_models()
    write_credits(tree_report)
    log("TOTAL downloaded: %.1f MB" % (downloaded_bytes / 1e6))


if __name__ == "__main__":
    main()
