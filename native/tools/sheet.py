#!/usr/bin/env python3
"""sheet.py out.jpg cols img... : contact sheet (each cell labelled with its file name)."""
import sys
from PIL import Image, ImageDraw
out, cols, files = sys.argv[1], int(sys.argv[2]), sys.argv[3:]
ims = [Image.open(f).convert("RGB") for f in files]
w = min(960, ims[0].width); h = int(ims[0].height * w / ims[0].width)
rows = (len(ims) + cols - 1) // cols
S = Image.new("RGB", (w * cols, h * rows), (0, 0, 0))
d = ImageDraw.Draw(S)
for i, (im, f) in enumerate(zip(ims, files)):
    x, y = (i % cols) * w, (i // cols) * h
    S.paste(im.resize((w, h), Image.LANCZOS), (x, y))
    d.text((x + 8, y + 6), f.split("/")[-1], fill=(255, 255, 0))
S.save(out, quality=88)
print("sheet", out, S.size)
