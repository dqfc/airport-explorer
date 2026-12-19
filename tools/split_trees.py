#!/usr/bin/env python3
"""Split baked tree billboards (assets/trees/<id>.png) that hold several trees side
by side into one image per tree: assets/trees/<id>_<n>.png, listed in sprites.json.
Run after tools/bake_trees.gd. Needs Pillow."""
import json
import os
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "trees")
sprites = {}
for f in sorted(os.listdir(ROOT)):
    if not f.endswith(".png") or "_s" in f[-7:]:
        continue
    tid = f[:-4]
    im = Image.open(os.path.join(ROOT, f)).convert("RGBA")
    a = im.getchannel("A")
    w, h = im.size
    cols = [max(a.crop((x, 0, x + 1, h)).getdata()) > 40 for x in range(w)]
    segs, start = [], None
    for x, on in enumerate(cols + [False]):
        if on and start is None:
            start = x
        elif not on and start is not None:
            if x - start > w * 0.08:
                segs.append((start, x))
            start = None
    out = []
    for k, (x0, x1) in enumerate(segs):
        piece = im.crop((max(0, x0 - 2), 0, min(w, x1 + 2), h))
        bb = piece.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox()
        piece = piece.crop((0, bb[1], piece.width, bb[3]))
        name = f"{tid}_s{k}.png"
        piece.save(os.path.join(ROOT, name))
        out.append({"file": name, "aspect": piece.width / piece.height})
    os.remove(os.path.join(ROOT, f))
    sprites[tid] = out
    print(tid, len(out))
with open(os.path.join(ROOT, "sprites.json"), "w") as fh:
    json.dump(sprites, fh, indent=1)
