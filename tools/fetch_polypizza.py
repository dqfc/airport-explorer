#!/usr/bin/env python3
"""Download CC0 low-poly models from Poly Pizza (https://poly.pizza): people,
cars, palm trees and street furniture, mostly by Quaternius and Kay Lousberg.

Each model's page is checked: only models whose licence is CC0 are saved.
Writes assets/pp/<name>.glb and assets/pp/CREDITS.md. Standard library only.
Usage: python3 tools/fetch_polypizza.py
"""
import os
import re
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "pp")
UA = {"User-Agent": "airport-explorer-game-assets/1.0"}

# name -> Poly Pizza public id
MODELS = {
    # people (rigged and animated)
    "person_man": "HMnuH5geEG", "person_business_man": "JFrLIKqvCH", "person_man_suit": "mQnGoME1ez",
    "person_worker": "Yg2bQZO6Hj", "person_matt": "66kQ4dBBC7", "person_sam": "UcLErL2W37",
    "person_punk": "djXoqejw6w", "person_beach": "DojKLcO34E", "person_woman_a": "9kF7eTDbhO",
    "person_woman_b": "nIItLV9nxS", "person_woman_c": "qJ2gsTUBHL", "person_woman_casual": "jpKRgGDxhk",
    "person_woman_dress": "zMyPlQXBzq", "person_woman": "AQsd9ngvKU", "person_woman_tanktop": "XqzeZGB7iU",
    "person_human": "c3Ibh9I3udk",
    # vehicles
    "car_sedan": "Cz6yDaUcM9", "car_compact": "unqqkULtRU", "car_suv": "xsMtZhBkxL", "car_pickup": "qn4grQgHm8",
    "car_hatchback": "BG0KAhmGDt", "car_stationwagon": "vTTTjDoxhV", "car_taxi": "x43lOScTpN",
    "car_taxi_b": "u5PhZQ35XG", "car_police": "BwwnUrWGmV", "car_police_b": "Uj7i2vlmir",
"car_sports": "1mkmFkAz5v",
    # street furniture
    "traffic_cone": "lAx8JytxGD", "traffic_barrier": "cM3aJPU9NS", "bollard": "wCUxgt2jSP",
    "fire_hydrant": "DKkMQbEklp", "traffic_light": "apWcPbwhlq", "metal_fence": "qWKhREFj7H",
"trashcan_large": "eYNKnGlhon", "dumpster": "PKsbolkZSr", "bench_park": "jLxjFxFRpw",
    # luggage
    "bag_suitcase": "7DsKpns9FM", "bag_backpack": "vF7TuXCPDH", "bag_duffel": "rysPhwuIP4", "bag_briefcase": "3fFsumkkQD",
}


def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=120) as r:
        return r.read()


def main():
    os.makedirs(OUT, exist_ok=True)
    credits = ["# Poly Pizza models", "",
               "Downloaded from [Poly Pizza](https://poly.pizza); every model below is CC0 1.0 (public domain).", "",
               "| File | Title | Author | Source |", "|---|---|---|---|"]
    for name, pid in MODELS.items():
        page = get(f"https://poly.pizza/m/{pid}").decode("utf-8", "replace")
        lic = re.search(r'"Licence":"([^"]+)"', page)
        title = re.search(r'"Title":"((?:[^"\\]|\\.)*)"', page)
        author = re.search(r'"Creator":\{"Username":"([^"]+)"', page)
        glb = re.search(r'https://static\.poly\.pizza/[0-9a-f-]+\.glb', page)
        if not (lic and glb) or not lic.group(1).startswith("CC0"):
            print(f"  skip {name}: licence {lic.group(1) if lic else '?'}")
            continue
        path = os.path.join(OUT, name + ".glb")
        if not os.path.exists(path):
            data = get(glb.group(0))
            with open(path, "wb") as fh:
                fh.write(data)
            time.sleep(0.5)
        t = title.group(1) if title else name
        a = author.group(1) if author else "?"
        credits.append(f"| `{name}.glb` | {t} | {a} | https://poly.pizza/m/{pid} |")
        print(f"  {name}: {t} by {a}")
    with open(os.path.join(OUT, "CREDITS.md"), "w") as fh:
        fh.write("\n".join(credits) + "\n")


if __name__ == "__main__":
    main()
