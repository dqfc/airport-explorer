#!/usr/bin/env python3
"""Download CC0 models and skies from Poly Haven (https://polyhaven.com).

  assets/models/<id>/   glTF props used directly in the game (1k textures)
  assets_src/trees/<id> high-detail trees, only used by tools/bake_trees.gd to
                        render lightweight billboard "impostors" (not imported)
  assets/sky/<id>.hdr   sky panoramas (2k)

Also writes assets/CREDITS.md. Only the Python standard library is used.
Usage: python3 tools/fetch_assets.py
"""
import json
import os
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UA = "airport-explorer-game-assets/1.0"
API = "https://api.polyhaven.com"

PROPS = [
    "potted_plant_04", "planter_box_01", "metal_trash_can", "WetFloorSign_01", "korean_fire_extinguisher_01",
    "mid_century_lounge_chair", "modern_arm_chair_01", "Sofa_01", "modern_coffee_table_01", "CashRegister_01",
    "outdoor_table_chair_set_01", "bar_chair_round_01", "security_camera_01", "vintage_suitcase",
    "street_lamp_01", "street_lamp_02", "exterior_aircon_unit", "utility_box_01", "shrub_03", "shrub_04",
    "rock_07", "Barrel_01", "wooden_crate_01", "plastic_crate_02", "painted_wooden_bench",
    "modular_street_seating", "cardboard_box_01", "Television_01", "propane_tank", "power_box_01",
    "calathea_orbifolia_01", "anthurium_botany_01", "fern_02",
    "concrete_road_barrier_02", "wheelchair_01", "wall_clock", "potted_plant_02",
    "planter_box_02", "planter_box_03", "sofa_02", "coffee_table_round_01", "CoffeeCart_01", "pachira_aquatica_01",
    "security_light", "modern_ceiling_lamp_01", "metal_office_desk", "plastic_monobloc_chair_01",
    "wooden_picnic_table", "trashbag", "water_manhole_cover", "hand_truck", "television_02", "shrub_02",
    "wild_rooibos_bush", "standing_chalkboard_01", "side_table_01", "security_camera_02",
]
TREES = ["jacaranda_tree", "quiver_tree_01", "searsia_lucida", "fir_sapling", "pine_sapling_small", "island_tree_02"]
SKIES = ["kloofendal_48d_partly_cloudy_puresky", "qwantani_dusk_2_puresky", "kloofendal_overcast_puresky"]


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=300) as r:
        return r.read()


def save(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = get(url)
    with open(path, "wb") as fh:
        fh.write(data)


def fetch_model(asset_id, folder):
    files = json.loads(get(f"{API}/files/{asset_id}"))
    g = files["gltf"]["1k"]["gltf"]
    save(g["url"], os.path.join(folder, asset_id + ".gltf"))
    for rel, inc in g.get("include", {}).items():
        save(inc["url"], os.path.join(folder, rel))
    print("  model", asset_id)


def fetch_sky(asset_id, folder):
    files = json.loads(get(f"{API}/files/{asset_id}"))
    save(files["hdri"]["2k"]["hdr"]["url"], os.path.join(folder, asset_id + ".hdr"))
    print("  sky", asset_id)


def main():
    info = {}
    jobs = []
    for a in PROPS:
        jobs.append((fetch_model, a, os.path.join(ROOT, "assets", "models", a)))
    for a in TREES:
        jobs.append((fetch_model, a, os.path.join(ROOT, "assets_src", "trees", a)))
    for a in SKIES:
        jobs.append((fetch_sky, a, os.path.join(ROOT, "assets", "sky")))
    os.makedirs(os.path.join(ROOT, "assets_src"), exist_ok=True)
    open(os.path.join(ROOT, "assets_src", ".gdignore"), "w").close()
    with ThreadPoolExecutor(4) as ex:
        for f in [ex.submit(fn, a, d) for fn, a, d in jobs]:
            f.result()
    for _, a, _ in jobs:
        meta = json.loads(get(f"{API}/info/{a}"))
        info[a] = (meta.get("name", a), ", ".join(meta.get("authors", {}).keys()))
    lines = ["# Asset credits", "",
             "All models and skies below are from [Poly Haven](https://polyhaven.com) and are CC0 (public domain).",
             "Trees are only used to render billboard images (`assets/trees/`).", "",
             "| Asset | Poly Haven ID | Author(s) |", "|---|---|---|"]
    for a, (name, authors) in info.items():
        lines.append(f"| {name} | [{a}](https://polyhaven.com/a/{a}) | {authors} |")
    with open(os.path.join(ROOT, "assets", "CREDITS.md"), "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("done")


if __name__ == "__main__":
    sys.exit(main())
