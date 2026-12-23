#!/usr/bin/env python3
"""sheet.py <frames_dir> <out.jpg> <centre_frame> [before] [after] [cols] [label]
Contact sheet of consecutive frames around one moment, each stamped with its frame number, for stepping
through an impact. Frames are downscaled to 640 wide."""
import sys, os
from PIL import Image, ImageDraw
d, out, c = sys.argv[1], sys.argv[2], int(sys.argv[3])
before = int(sys.argv[4]) if len(sys.argv) > 4 else 3
after = int(sys.argv[5]) if len(sys.argv) > 5 else 8
cols = int(sys.argv[6]) if len(sys.argv) > 6 else 4
label = sys.argv[7] if len(sys.argv) > 7 else ""
frames = [f for f in range(c - before, c + after + 1) if os.path.exists(os.path.join(d, "f%08d.png" % f))]
if not frames:
    sys.exit("no frames found around %d" % c)
W, H = 640, 360
rows = (len(frames) + cols - 1) // cols
sheet = Image.new("RGB", (cols * W, rows * H), (0, 0, 0))
for i, f in enumerate(frames):
    im = Image.open(os.path.join(d, "f%08d.png" % f)).convert("RGB")
    crop = os.environ.get("CROP")
    if crop:
        x, y, w, h = [float(v) for v in crop.split(",")]
        im = im.crop((int(x * im.width), int(y * im.height), int((x + w) * im.width), int((y + h) * im.height)))
    im = im.resize((W, H), Image.LANCZOS)
    dr = ImageDraw.Draw(im)
    tag = "f%d%s" % (f, "  <- " + label if f == c and label else "")
    dr.rectangle((0, 0, 8 + 7 * len(tag), 16), fill=(0, 0, 0))
    dr.text((4, 2), tag, fill=(255, 255, 0) if f == c else (255, 255, 255))
    sheet.paste(im, ((i % cols) * W, (i // cols) * H))
sheet.save(out, quality=82)
print("wrote", out, sheet.size, "frames", frames[0], "to", frames[-1])
