#!/usr/bin/env python3
"""Download the PBR textures the game uses from ambientCG (https://ambientcg.com).

Every ambientCG asset is CC0 (public domain), so no attribution is required,
but textures/CREDITS.md lists them anyway. Only the colour, normal (OpenGL)
and roughness maps of the 1K JPG set are kept.

Usage: python3 tools/fetch_textures.py [--force]
"""
import io
import os
import sys
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "textures")
UA = "airport-explorer-game-texturefetch/1.0"

# game name -> ambientCG asset id
TEXTURES = {
    "asphalt": "Asphalt031",
    "roof_tiles": "RoofingTiles013A",
    "paving": "PavingStones131",
    "forest_ground": "Ground037",
    "rock": "Rock030",
    "dry_ground": "Ground048",
    "road": "Road007",
    "concrete": "Concrete034",
    "apron": "Concrete042A",
    "grass": "Grass004",
    "sand": "Ground054",
    "gravel": "Gravel023",
    "terrazzo": "Terrazzo013",
    "carpet": "Carpet016",
    "seat_fabric": "Fabric026",
    "metal_panels": "MetalPlates006",
    "corrugated": "CorrugatedSteel005",
    "facade_office": "Facade021A",
    "facade_glass": "Facade024A",
    "bricks": "Bricks105",
    "plaster": "Plaster001",
    "plastic": "Plastic010",
    "wood": "WoodFloor051",
    "leather": "Leather037",
}
MAPS = {"_Color.jpg": "albedo.jpg", "_NormalGL.jpg": "normal.jpg", "_Roughness.jpg": "roughness.jpg"}


def main():
    force = "--force" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    credits = ["# Texture credits", "",
               "All textures are from ambientCG (https://ambientcg.com) and are licensed CC0 1.0 (public domain).", ""]
    for name, asset in TEXTURES.items():
        d = os.path.join(OUT, name)
        credits.append(f"- `{name}/`: {asset} — https://ambientcg.com/view?id={asset}")
        if os.path.exists(os.path.join(d, "albedo.jpg")) and not force:
            print(f"{name}: present")
            continue
        url = f"https://ambientcg.com/get?file={asset}_1K-JPG.zip"
        print(f"{name}: downloading {asset}")
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=300) as r:
            data = r.read()
        os.makedirs(d, exist_ok=True)
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            for member in z.namelist():
                base = os.path.basename(member)
                for suffix, target in MAPS.items():
                    if base.endswith(suffix):
                        with open(os.path.join(d, target), "wb") as fh:
                            fh.write(z.read(member))
    with open(os.path.join(OUT, "CREDITS.md"), "w") as fh:
        fh.write("\n".join(credits) + "\n")
        fh.write("\nNote: `seat_fabric/albedo.jpg` was converted to greyscale so each airline's seat colour can tint it.\n")


if __name__ == "__main__":
    main()
