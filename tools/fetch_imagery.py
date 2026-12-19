#!/usr/bin/env python3
"""Fetch satellite imagery and the wide "outer" terrain for each airport.

  * Sentinel-2 cloudless 2017 (gaps filled from 2016) by EOX IT Services GmbH
    (https://s2maps.eu), contains modified Copernicus Sentinel data 2016 & 2017.
    Licence: CC BY 4.0.
    (Only the 2016/2017 layers are CC BY; later years are non-commercial.)
  * AWS Terrain Tiles (Terrarium) for the outer terrain ring.

Writes, per airport:
  data/imagery/<ICAO>_inner.jpg   2048 px, covers the playable square (+-radius)
  data/imagery/<ICAO>_outer.jpg   2048 px, covers +-OUTER_RADIUS around the airport
  data/airports/<ICAO>_outer.json height grid for the outer ring

Needs Pillow (pip install pillow).
Usage: python3 tools/fetch_imagery.py [ICAO ...]
"""
import io
import json
import math
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor

from PIL import Image, ImageStat

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_data import DATA, Proj, decode_png, http_get, tile_xy, TERRAIN_URL  # noqa: E402

IMG_URL = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2017_3857/default/g/{z}/{y}/{x}.jpg"
# The 2017 layer lacks high-zoom data in places (it serves flat placeholder tiles
# there); the 2016 layer, also CC BY 4.0, fills those gaps.
IMG_URL_2016 = "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg"
INNER_ZOOM = 14
OUTER_ZOOM = 11
OUTER_RADIUS = 40000.0
OUTER_GRID = 161
OUTER_TERRAIN_ZOOM = 10
SIZE = 2048
ATTRIBUTION = ("Imagery: Sentinel-2 cloudless 2016/2017 by EOX IT Services GmbH (s2maps.eu), "
               "contains modified Copernicus Sentinel data 2016 & 2017, CC BY 4.0.")


def mosaic(proj, radius, z, url, decode, check=None):
    lat_n, lon_w = proj.inv(-radius, -radius)
    lat_s, lon_e = proj.inv(radius, radius)
    x0, y0 = tile_xy(lat_n, lon_w, z)
    x1, y1 = tile_xy(lat_s, lon_e, z)
    keys = [(tx, ty) for tx in range(int(x0), int(x1) + 1) for ty in range(int(y0), int(y1) + 1)]

    def get(k):
        t = decode(http_get(url.format(z=z, x=k[0], y=k[1])))
        if check is None or not check(t):
            return k, t
        # try the 2016 layer, then lower zooms of both layers (upscaled)
        for dz in range(0, 5):
            zz = z - dz
            px, py = k[0] >> dz, k[1] >> dz
            for u in ([IMG_URL_2016] if dz == 0 else [url, IMG_URL_2016]):
                t2 = decode(http_get(u.format(z=zz, x=px, y=py)))
                if not check(t2):
                    if dz:
                        span = 256 >> dz
                        ox = (k[0] - (px << dz)) * span
                        oy = (k[1] - (py << dz)) * span
                        t2 = t2.crop((ox, oy, ox + span, oy + span)).resize((256, 256), Image.BICUBIC)
                    return k, t2
        return k, t

    with ThreadPoolExecutor(2) as ex:
        tiles = dict(ex.map(get, keys))
    print(f"    {len(tiles)} tiles at zoom {z}")
    return tiles, int(x0), int(y0), int(x1), int(y1)


PLACEHOLDER = [(255, 255, 255), (24, 44, 77)]


def _flat(im):
    """Where a layer has no imagery the server sends a placeholder: plain white land
    and plain navy (24, 44, 77) sea. Real imagery almost never has those exact colours."""
    small = im.resize((64, 64), Image.NEAREST)
    n = 0
    for px in small.getdata():
        if any(abs(px[0] - c[0]) + abs(px[1] - c[1]) + abs(px[2] - c[2]) < 12 for c in PLACEHOLDER):
            n += 1
    return n > 64 * 64 * 0.08


def _sat_tile(raw, url_args=None):
    return Image.open(io.BytesIO(raw)).convert("RGB")


def satellite(proj, radius, z):
    def decode(raw):
        return _sat_tile(raw)
    tiles, tx0, ty0, tx1, ty1 = mosaic(proj, radius, z, IMG_URL, decode, check=_flat)
    big = Image.new("RGB", ((tx1 - tx0 + 1) * 256, (ty1 - ty0 + 1) * 256))
    for (tx, ty), im in tiles.items():
        big.paste(im, ((tx - tx0) * 256, (ty - ty0) * 256))
    # Columns map linearly to longitude; rows are resampled one by one (Mercator in latitude).
    lat_n, lon_w = proj.inv(-radius, -radius)
    lat_s, lon_e = proj.inv(radius, radius)
    gx0 = (tile_xy(lat_n, lon_w, z)[0] - tx0) * 256
    gx1 = (tile_xy(lat_n, lon_e, z)[0] - tx0) * 256
    strip = big.crop((int(gx0), 0, int(math.ceil(gx1)), big.height)).resize((SIZE, big.height), Image.LANCZOS)
    out = Image.new("RGB", (SIZE, SIZE))
    for j in range(SIZE):
        zz = -radius + (j + 0.5) / SIZE * 2.0 * radius
        lat, _ = proj.inv(0.0, zz)
        gy = (tile_xy(lat, proj.lon0, z)[1] - ty0) * 256
        row = strip.crop((0, int(gy), SIZE, int(gy) + 1))
        out.paste(row, (0, j))
    return out


def outer_heights(proj, elev):
    z = OUTER_TERRAIN_ZOOM
    tiles, *_ = mosaic(proj, OUTER_RADIUS, z, TERRAIN_URL, decode_png)

    def px(gx, gy):
        t = tiles.get((int(gx // 256), int(gy // 256)))
        return 0.0 if t is None else t[int(gy) % 256][int(gx) % 256]

    cell = 2.0 * OUTER_RADIUS / (OUTER_GRID - 1)
    out = []
    for j in range(OUTER_GRID):
        for i in range(OUTER_GRID):
            lat, lon = proj.inv(-OUTER_RADIUS + i * cell, -OUTER_RADIUS + j * cell)
            fx, fy = tile_xy(lat, lon, z)
            gx, gy = fx * 256 - 0.5, fy * 256 - 0.5
            ix, iy = math.floor(gx), math.floor(gy)
            ax, ay = gx - ix, gy - iy
            a = px(ix, iy) * (1 - ax) + px(ix + 1, iy) * ax
            b = px(ix, iy + 1) * (1 - ax) + px(ix + 1, iy + 1) * ax
            out.append(round(a * (1 - ay) + b * ay - elev, 1))
    return out


def placeholder_share(im):
    small = im.resize((128, 128), Image.NEAREST)
    n = sum(1 for px in small.getdata() if any(abs(px[0] - c[0]) + abs(px[1] - c[1]) + abs(px[2] - c[2]) < 12 for c in PLACEHOLDER))
    return n / (128 * 128)


def patch_placeholders(im):
    """Recolour any remaining placeholder pixels: white land -> muted vegetation,
    navy sea -> deep water."""
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b = px[x, y]
            if r > 248 and g > 248 and b > 248:
                px[x, y] = (96, 110, 78)
            elif abs(r - 24) + abs(g - 44) + abs(b - 77) < 10:
                px[x, y] = (16, 38, 60)
    return im


def main():
    wanted = sys.argv[1:]
    with open(os.path.join(DATA, "airports.json")) as fh:
        airports = json.load(fh)["airports"]
    os.makedirs(os.path.join(DATA, "imagery"), exist_ok=True)
    for ap in airports:
        if wanted and ap["icao"] not in wanted:
            continue
        path = os.path.join(DATA, "airports", ap["icao"] + ".json")
        if not os.path.exists(path):
            print(f"{ap['icao']}: run fetch_data.py first")
            continue
        with open(path) as fh:
            d = json.load(fh)
        proj = Proj(ap["lat"], ap["lon"])
        print(f"{ap['icao']} - {ap['name']}")
        inner = satellite(proj, d["radius"], INNER_ZOOM)
        inner_path = os.path.join(DATA, "imagery", ap["icao"] + "_inner.jpg")
        if placeholder_share(inner) > 0.3:
            # no real imagery here: the game paints the ground from OpenStreetMap instead
            print("  no satellite imagery of the airport area; using map colours")
            if os.path.exists(inner_path):
                os.remove(inner_path)
                if os.path.exists(inner_path + ".import"):
                    os.remove(inner_path + ".import")
        else:
            inner.save(inner_path, quality=88)
        patch_placeholders(satellite(proj, OUTER_RADIUS, OUTER_ZOOM)).save(os.path.join(DATA, "imagery", ap["icao"] + "_outer.jpg"), quality=85)
        heights = outer_heights(proj, d["elevation"])
        with open(os.path.join(DATA, "airports", ap["icao"] + "_outer.json"), "w") as fh:
            json.dump({"radius": OUTER_RADIUS, "grid": OUTER_GRID, "heights": heights, "attribution": ATTRIBUTION}, fh, separators=(",", ":"))
        print("  done")


if __name__ == "__main__":
    main()
