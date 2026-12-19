#!/usr/bin/env python3
"""Add surface car parks (OpenStreetMap amenity=parking) to existing airport
data files as a "parking" list of local polygons. Multi-storey car parks are
already buildings. Usage: python3 tools/fetch_parking.py [ICAO ...]
"""
import json
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_data import DATA, OVERPASS, Proj, http_get, poly_area, simplify  # noqa: E402

RADIUS = 6000


def main():
    aps = json.load(open(os.path.join(DATA, "airports.json")))["airports"]
    want = set(sys.argv[1:])
    for ap in aps:
        if want and ap["icao"] not in want:
            continue
        path = os.path.join(DATA, "airports", ap["icao"] + ".json")
        d = json.load(open(path))
        proj = Proj(ap["lat"], ap["lon"])
        r = min(RADIUS, d.get("radius", 8000))
        s, w = proj.inv(-r, r)
        n, e = proj.inv(r, -r)
        q = f"""[out:json][timeout:120];
way["amenity"="parking"]["parking"!~"^(multi-storey|underground|rooftop)$"]({s:.5f},{w:.5f},{n:.5f},{e:.5f});
out geom qt;"""
        body = urllib.parse.urlencode({"data": q}).encode()
        osm = None
        for url in OVERPASS:
            try:
                osm = json.loads(http_get(url, data=body, tries=3))
                break
            except Exception as ex:  # noqa: BLE001
                print("   ", url, ex)
        if osm is None:
            continue
        out = []
        for el in osm.get("elements", []):
            pts = [proj.fwd(g["lat"], g["lon"]) for g in el.get("geometry", []) if g]
            if len(pts) < 4 or pts[0] != pts[-1]:
                continue
            p = simplify(pts[:-1], 1.0)
            a = abs(poly_area(p))
            if a < 150 or a > 400000:
                continue
            out.append({"poly": [[round(x, 1), round(z, 1)] for x, z in p], "area": round(a)})
        d["parking"] = out
        with open(path, "w") as fh:
            json.dump(d, fh, separators=(",", ":"))
        print(f"{ap['icao']}: {len(out)} car parks")


if __name__ == "__main__":
    main()
