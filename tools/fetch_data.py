#!/usr/bin/env python3
"""Fetch real-world data for every airport in data/airports.json.

Sources (all open data, no API key needed):
  * OpenStreetMap via the Overpass API  - runways, taxiways, aprons, terminals,
    gates, stands, jet bridges, buildings, roads, water, land use, place names.
    (c) OpenStreetMap contributors, ODbL.
  * AWS Terrain Tiles (Terrarium encoding, from Mapzen / SRTM / GMTED / ETOPO)
    - ground and sea-floor elevation.
  * Natural Earth 1:110m land polygons (public domain) - world map outline.

Usage:
    python3 tools/fetch_data.py            # all airports missing data
    python3 tools/fetch_data.py EGLL KJFK  # (re)fetch specific airports
    python3 tools/fetch_data.py --world    # (re)build the world outline only

Only the Python standard library is used.
"""
import json
import math
import os
import struct
import sys
import time
import urllib.parse
import urllib.request
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "data")
OVERPASS = ["https://overpass-api.de/api/interpreter",
            "https://overpass.kumi.systems/api/interpreter"]
TERRAIN_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
NE_LAND_URL = ("https://raw.githubusercontent.com/nvkelso/natural-earth-vector/"
               "master/geojson/ne_110m_land.geojson")
UA = "airport-explorer-game-datafetch/1.0"
TERRAIN_ZOOM = 13
GRID = 257                 # terrain samples per side
BUILDING_RADIUS = 4500     # metres around the airport centre for city buildings
MAX_BUILDINGS = 14000
FLATTEN_BLEND = 700.0      # metres over which the flattened airfield blends into terrain


def http_get(url, data=None, tries=4):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=400) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            last = e
            print(f"    request failed ({e}); retrying in {5 * (i + 1)}s")
            time.sleep(5 * (i + 1))
    raise RuntimeError(f"giving up on {url[:80]}: {last}")


# --------------------------------------------------------------------------- projection
class Proj:
    def __init__(self, lat0, lon0):
        self.lat0, self.lon0 = lat0, lon0
        self.kx = 111320.0 * math.cos(math.radians(lat0))
        self.kz = 110574.0

    def fwd(self, lat, lon):
        """lat/lon -> local metres. x = east, z = south (Godot's -Z is north)."""
        return ((lon - self.lon0) * self.kx, -(lat - self.lat0) * self.kz)

    def inv(self, x, z):
        return (self.lat0 - z / self.kz, self.lon0 + x / self.kx)


# --------------------------------------------------------------------------- PNG decoding
def decode_png(raw):
    assert raw[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    pos, idat, w = 8, b"", 0
    while pos < len(raw):
        ln, typ = struct.unpack(">I4s", raw[pos:pos + 8])
        body = raw[pos + 8:pos + 8 + ln]
        if typ == b"IHDR":
            w, h, depth, ctype = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and ctype in (2, 6), "unsupported PNG"
            bpp = 3 if ctype == 2 else 4
        elif typ == b"IDAT":
            idat += body
        pos += 12 + ln
    data = zlib.decompress(idat)
    stride = w * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(h):
        f = data[i]
        line = bytearray(data[i + 1:i + 1 + stride])
        i += 1 + stride
        if f == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 255
        elif f == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((a + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a = line[x - bpp] if x >= bpp else 0
                b = prev[x]
                c = prev[x - bpp] if x >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append(line)
        prev = line
    heights = []
    for line in rows:
        heights.append([line[x * bpp] * 256 + line[x * bpp + 1] + line[x * bpp + 2] / 256.0 - 32768.0
                        for x in range(w)])
    return heights


def tile_xy(lat, lon, z):
    n = 2 ** z
    x = (lon + 180.0) / 360.0 * n
    lr = math.radians(lat)
    y = (1.0 - math.asinh(math.tan(lr)) / math.pi) / 2.0 * n
    return x, y


def fetch_terrain(proj, radius):
    z = TERRAIN_ZOOM
    lat_n, lon_w = proj.inv(-radius, -radius)
    lat_s, lon_e = proj.inv(radius, radius)
    x0, y0 = tile_xy(lat_n, lon_w, z)
    x1, y1 = tile_xy(lat_s, lon_e, z)
    tiles = {}
    for tx in range(int(x0), int(x1) + 1):
        for ty in range(int(y0), int(y1) + 1):
            print(f"    terrain tile {z}/{tx}/{ty}")
            tiles[(tx, ty)] = decode_png(http_get(TERRAIN_URL.format(z=z, x=tx, y=ty)))

    def px(gx, gy):
        tx, ty = int(gx // 256), int(gy // 256)
        t = tiles.get((tx, ty))
        if t is None:
            return 0.0
        return t[int(gy) % 256][int(gx) % 256]

    def sample(lat, lon):
        fx, fy = tile_xy(lat, lon, z)
        gx, gy = fx * 256 - 0.5, fy * 256 - 0.5
        ix, iy = math.floor(gx), math.floor(gy)
        ax, ay = gx - ix, gy - iy
        a = px(ix, iy) * (1 - ax) + px(ix + 1, iy) * ax
        b = px(ix, iy + 1) * (1 - ax) + px(ix + 1, iy + 1) * ax
        return a * (1 - ay) + b * ay

    cell = 2.0 * radius / (GRID - 1)
    grid = []
    for j in range(GRID):
        for i in range(GRID):
            lat, lon = proj.inv(-radius + i * cell, -radius + j * cell)
            grid.append(sample(lat, lon))
    return grid


# --------------------------------------------------------------------------- geometry helpers
def point_in_poly(x, z, poly):
    inside = False
    n = len(poly)
    for k in range(n):
        x1, z1 = poly[k]
        x2, z2 = poly[(k + 1) % n]
        if (z1 > z) != (z2 > z):
            xi = x1 + (z - z1) * (x2 - x1) / (z2 - z1)
            if xi > x:
                inside = not inside
    return inside


def dist_to_poly(x, z, poly):
    best = 1e18
    n = len(poly)
    for k in range(n):
        x1, z1 = poly[k]
        x2, z2 = poly[(k + 1) % n]
        dx, dz = x2 - x1, z2 - z1
        L = dx * dx + dz * dz
        t = 0.0 if L == 0 else max(0.0, min(1.0, ((x - x1) * dx + (z - z1) * dz) / L))
        px, pz = x1 + t * dx - x, z1 + t * dz - z
        best = min(best, px * px + pz * pz)
    return math.sqrt(best)


def poly_area(poly):
    a = 0.0
    for k in range(len(poly)):
        x1, z1 = poly[k]
        x2, z2 = poly[(k + 1) % len(poly)]
        a += x1 * z2 - x2 * z1
    return abs(a) * 0.5


def centroid(pts):
    return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))


def simplify(pts, min_d=1.0):
    out = []
    for p in pts:
        if not out or math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) >= min_d:
            out.append(p)
    return out


def rnd(pts):
    return [[round(p[0], 1), round(p[1], 1)] for p in pts]


def stitch(ways):
    """Join way segments (lists of points) into closed rings."""
    ways = [list(w) for w in ways if len(w) >= 2]
    rings = []
    while ways:
        cur = ways.pop()
        changed = True
        while changed and cur[0] != cur[-1]:
            changed = False
            for k, w in enumerate(ways):
                if w[0] == cur[-1]:
                    cur += w[1:]
                elif w[-1] == cur[-1]:
                    cur += w[::-1][1:]
                elif w[-1] == cur[0]:
                    cur = w[:-1] + cur
                elif w[0] == cur[0]:
                    cur = w[::-1][:-1] + cur
                else:
                    continue
                ways.pop(k)
                changed = True
                break
        if len(cur) >= 4:
            rings.append(cur)
    return rings


def parse_height(tags):
    h = tags.get("height") or tags.get("building:height")
    if h:
        try:
            return float(h.replace("m", "").strip().split(";")[0])
        except ValueError:
            pass
    lv = tags.get("building:levels")
    if lv:
        try:
            return float(lv.split(";")[0]) * 3.2
        except ValueError:
            pass
    return None


def parse_width(tags, default):
    w = tags.get("width")
    if w:
        try:
            return float(w.replace("m", "").strip().split(";")[0])
        except ValueError:
            pass
    return default


# --------------------------------------------------------------------------- overpass
def overpass(ap, radius):
    proj = Proj(ap["lat"], ap["lon"])
    s, w = proj.inv(-radius, radius)
    n, e = proj.inv(radius, -radius)
    bb = f"{s:.5f},{w:.5f},{n:.5f},{e:.5f}"
    bs, bw = proj.inv(-BUILDING_RADIUS, BUILDING_RADIUS)
    bn, be = proj.inv(BUILDING_RADIUS, -BUILDING_RADIUS)
    bbb = f"{bs:.5f},{bw:.5f},{bn:.5f},{be:.5f}"
    q = f"""[out:json][timeout:300][maxsize:536870912];
(
  nwr["aeroway"]({bb});
  way["highway"~"^(motorway|trunk|primary|secondary|tertiary|motorway_link|trunk_link|primary_link|secondary_link|residential|unclassified)$"]({bb});
  nwr["natural"~"^(water|wood|beach|sand|wetland|scrub)$"]({bb});
  nwr["landuse"~"^(forest|residential|industrial|commercial|retail|farmland|grass|meadow|recreation_ground|cemetery|reservoir|basin)$"]({bb});
  nwr["leisure"~"^(park|golf_course|pitch)$"]({bb});
  way["waterway"~"^(river|canal)$"]({bb});
  way["railway"="rail"]({bb});
  node["place"~"^(city|town|suburb|village|neighbourhood|quarter|island)$"]["name"]({bb});
  node["tourism"~"^(attraction|museum|viewpoint)$"]["name"]({bb});
  nwr["man_made"="tower"]["tower:type"~"^(aircraft_control|airport_control)$"]({bb});
  way["building"]({bbb});
);
out geom qt;"""
    body = urllib.parse.urlencode({"data": q}).encode()
    last = None
    for url in OVERPASS:
        try:
            print(f"    querying {url}")
            return json.loads(http_get(url, data=body, tries=3))
        except Exception as ex:  # noqa: BLE001
            last = ex
    raise RuntimeError(f"overpass failed: {last}")


# --------------------------------------------------------------------------- processing
def process(ap):
    radius = ap.get("radius_m", 8000)
    proj = Proj(ap["lat"], ap["lon"])
    print(f"  fetching OpenStreetMap data (radius {radius} m)")
    osm = overpass(ap, radius)
    elements = osm.get("elements", [])
    print(f"    {len(elements)} elements")

    def way_pts(el):
        return [proj.fwd(g["lat"], g["lon"]) for g in el.get("geometry", []) if g]

    def polys_of(el):
        """Outer rings of a closed way or multipolygon relation."""
        if el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 4 and pts[0] == pts[-1]:
                return [pts[:-1]]
            return []
        if el["type"] == "relation":
            outers = []
            for m in el.get("members", []):
                if m.get("type") == "way" and m.get("role", "outer") in ("outer", "") and m.get("geometry"):
                    outers.append([proj.fwd(g["lat"], g["lon"]) for g in m["geometry"] if g])
            return [r[:-1] for r in stitch(outers)]
        return []

    out = {k: [] for k in ("runways", "taxiways", "aprons", "terminals", "hangars", "buildings",
                           "gates", "stands", "jet_bridges", "roads", "rails", "water", "rivers",
                           "landuse", "places", "pois", "towers", "windsocks")}
    aerodromes = []
    city_buildings = []

    for el in elements:
        t = el.get("tags", {})
        aw = t.get("aeroway")
        if aw == "aerodrome":
            for p in polys_of(el):
                aerodromes.append((p, t))
        elif aw == "runway" and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2 and pts[0] != pts[-1]:
                out["runways"].append({"pts": rnd(simplify(pts)), "width": parse_width(t, 45.0),
                                       "ref": t.get("ref", "")})
            else:
                for p in polys_of(el):
                    out["aprons"].append(rnd(simplify(p)))
        elif aw == "taxiway" and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2:
                out["taxiways"].append({"pts": rnd(simplify(pts)), "width": parse_width(t, 23.0),
                                        "ref": t.get("ref", "")})
        elif aw == "apron":
            for p in polys_of(el):
                out["aprons"].append(rnd(simplify(p)))
        elif aw == "terminal":
            for p in polys_of(el):
                if poly_area(p) > 400:
                    out["terminals"].append({"poly": rnd(simplify(p, 1.5)),
                                             "name": t.get("name", t.get("ref", "Terminal")),
                                             "height": parse_height(t) or 16.0})
        elif aw == "hangar" or (t.get("building") == "hangar"):
            for p in polys_of(el):
                out["hangars"].append({"poly": rnd(simplify(p)), "height": parse_height(t) or 22.0})
        elif aw == "control_tower" or (t.get("man_made") == "tower" and t.get("tower:type") in ("airport_control", "aircraft_control")):
            if el["type"] == "node":
                pos = proj.fwd(el["lat"], el["lon"])
                foot = 7.0
            else:
                polys = polys_of(el)
                if not polys:
                    continue
                pos = centroid(polys[0])
                foot = max(5.0, math.sqrt(poly_area(polys[0])) * 0.5)
            out["towers"].append({"pos": rnd([pos])[0], "height": parse_height(t) or 45.0, "radius": round(foot, 1)})
        elif aw == "windsock" and el["type"] == "node":
            out["windsocks"].append(rnd([proj.fwd(el["lat"], el["lon"])])[0])
        elif aw == "gate" and el["type"] == "node":
            out["gates"].append({"pos": rnd([proj.fwd(el["lat"], el["lon"])])[0],
                                 "ref": t.get("ref", t.get("name", ""))})
        elif aw == "parking_position" and el["type"] == "node":
            out["stands"].append({"pos": rnd([proj.fwd(el["lat"], el["lon"])])[0],
                                  "ref": t.get("ref", "")})
        elif aw == "jet_bridge" and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2:
                out["jet_bridges"].append(rnd(pts))
        elif "highway" in t and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2:
                out["roads"].append({"pts": rnd(simplify(pts, 2.0)), "kind": t["highway"],
                                     "name": t.get("name:en", t.get("name", "")),
                                     "bridge": t.get("bridge", "no") != "no",
                                     "tunnel": t.get("tunnel", "no") != "no"})
        elif t.get("railway") == "rail" and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2 and t.get("tunnel", "no") == "no":
                out["rails"].append(rnd(simplify(pts, 3.0)))
        elif t.get("waterway") in ("river", "canal") and el["type"] == "way":
            pts = way_pts(el)
            if len(pts) >= 2:
                out["rivers"].append({"pts": rnd(simplify(pts, 3.0)),
                                      "width": parse_width(t, 25.0 if t["waterway"] == "river" else 10.0)})
        elif t.get("natural") == "water" or t.get("landuse") in ("reservoir", "basin"):
            for p in polys_of(el):
                out["water"].append(rnd(simplify(p, 3.0)))
        elif "landuse" in t or t.get("natural") in ("wood", "beach", "sand", "wetland", "scrub") or "leisure" in t:
            kind = t.get("landuse") or t.get("natural") or t.get("leisure")
            for p in polys_of(el):
                out["landuse"].append({"kind": kind, "poly": rnd(simplify(p, 3.0))})
        elif "place" in t and el["type"] == "node" and "name" in t:
            out["places"].append({"name": t.get("name:en", t["name"]), "kind": t["place"],
                                  "pos": rnd([proj.fwd(el["lat"], el["lon"])])[0]})
        elif "tourism" in t and el["type"] == "node" and "name" in t:
            out["pois"].append({"name": t.get("name:en", t["name"]), "kind": t["tourism"],
                                "pos": rnd([proj.fwd(el["lat"], el["lon"])])[0]})
        elif "building" in t and el["type"] == "way":
            for p in polys_of(el):
                city_buildings.append((p, t))

    # main aerodrome: the polygon containing the reference point, otherwise the largest
    main = None
    for p, t in sorted(aerodromes, key=lambda a: -poly_area(a[0])):
        if point_in_poly(0, 0, p):
            main = p
            break
    if main is None and aerodromes:
        main = max(aerodromes, key=lambda a: poly_area(a[0]))[0]
    if main is None:
        main = [[-2000, -2000], [2000, -2000], [2000, 2000], [-2000, 2000]]
    main = simplify(main, 10.0)

    # buildings (skip ones that are already terminals / hangars), nearest first, capped
    city_buildings.sort(key=lambda b: math.hypot(*centroid(b[0])))
    for p, t in city_buildings[:MAX_BUILDINGS]:
        if t.get("aeroway") or t.get("building") == "hangar":
            continue
        a = poly_area(p)
        if a < 12:
            continue
        h = parse_height(t)
        if h is None:
            h = 4.0 + min(a, 4000) / 4000.0 * 8.0  # rough guess when OSM has no height
        out["buildings"].append({"poly": rnd(simplify(p, 0.8)), "height": round(h, 1),
                                 "kind": t.get("building", "yes"), "levels": t.get("building:levels", "")})

    print(f"    runways {len(out['runways'])}, taxiways {len(out['taxiways'])}, aprons {len(out['aprons'])}, "
          f"terminals {len(out['terminals'])}, gates {len(out['gates'])}, stands {len(out['stands'])}, "
          f"buildings {len(out['buildings'])}, roads {len(out['roads'])}")

    out.update(compute_terrain(ap, proj, radius, main))
    return out


def compute_terrain(ap, proj, radius, main):
    print("  fetching terrain")
    raw = fetch_terrain(proj, radius)
    cell = 2.0 * radius / (GRID - 1)
    inside = []
    for j in range(GRID):
        for i in range(GRID):
            x, z = -radius + i * cell, -radius + j * cell
            if point_in_poly(x, z, main):
                inside.append(raw[j * GRID + i])
    inside.sort()
    elev = inside[len(inside) // 2] if inside else raw[(GRID // 2) * GRID + GRID // 2]
    elev = max(elev, 2.0)
    heights = []
    for j in range(GRID):
        for i in range(GRID):
            x, z = -radius + i * cell, -radius + j * cell
            h = raw[j * GRID + i] - elev
            if point_in_poly(x, z, main):
                h = 0.0
            elif raw[j * GRID + i] <= 0.5:
                pass  # sea: never lift it toward the airfield level
            else:
                d = dist_to_poly(x, z, main)
                tt = min(1.0, d / FLATTEN_BLEND)
                tt = tt * tt * (3 - 2 * tt)
                h *= tt
            heights.append(round(h, 1))

    return {
        "icao": ap["icao"],
        "center": [ap["lat"], ap["lon"]],
        "elevation": round(elev, 1),
        "radius": radius,
        "aerodrome": rnd(main),
        "terrain": {"grid": GRID, "heights": heights},
        "attribution": "Map data (c) OpenStreetMap contributors (ODbL). Elevation: AWS Terrain Tiles (Mapzen, SRTM, GMTED, ETOPO1).",
    }


def build_world():
    print("building world outline from Natural Earth")
    gj = json.loads(http_get(NE_LAND_URL))
    rings = []
    for f in gj["features"]:
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        for poly in polys:
            ring = poly[0]
            rings.append([[round(c[0], 2), round(c[1], 2)] for c in ring])
    with open(os.path.join(DATA, "world_land.json"), "w") as fh:
        json.dump({"source": "Natural Earth 1:110m land (public domain)", "rings": rings}, fh,
                  separators=(",", ":"))


def main():
    args = sys.argv[1:]
    if "--world" in args or not os.path.exists(os.path.join(DATA, "world_land.json")):
        build_world()
        if args == ["--world"]:
            return
    with open(os.path.join(DATA, "airports.json")) as fh:
        airports = json.load(fh)["airports"]
    wanted = [a for a in args if not a.startswith("--")]
    for ap in airports:
        path = os.path.join(DATA, "airports", ap["icao"] + ".json")
        if wanted and ap["icao"] not in wanted:
            continue
        if not wanted and os.path.exists(path):
            print(f"{ap['icao']}: already have data, skipping")
            continue
        print(f"{ap['icao']} - {ap['name']}")
        if "--terrain-only" in args and os.path.exists(path):
            with open(path) as fh:
                data = json.load(fh)
            data.update(compute_terrain(ap, Proj(ap["lat"], ap["lon"]), data["radius"], data["aerodrome"]))
        else:
            data = process(ap)
        with open(path, "w") as fh:
            json.dump(data, fh, separators=(",", ":"))
        print(f"  wrote {path} ({os.path.getsize(path) // 1024} KB)")
        time.sleep(3)  # be polite to the Overpass servers


if __name__ == "__main__":
    main()
