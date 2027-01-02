#!/usr/bin/env python3
"""art.py FOLDER: the app's icon and launch pictures. Needs Pillow."""
import math, sys
from PIL import Image, ImageDraw
d = sys.argv[1]; n = 512; c = n / 2; g = Image.new("RGB", (n, n)); p = ImageDraw.Draw(g); line = (214, 232, 250)
for y in range(n): p.line((0, y, n, y), fill=tuple(int(a + (b - a) * y / n) for a, b in zip((92, 176, 245), (16, 74, 168))))
p.ellipse((66, 66, 446, 446), fill=(40, 112, 205), outline=line, width=12)
for w in (76, 142): p.ellipse((c - w, 66, c + w, 446), outline=line, width=7)
p.line((c, 66, c, 446), fill=line, width=7)
for h in (-96, 0, 96): w = math.sqrt(190 ** 2 - h ** 2); p.line((c - w, c + h, c + w, c + h), fill=line, width=7)
p.rounded_rectangle((286, 300, 470, 470), 34, fill=(226, 60, 44), outline=(255, 255, 255), width=10)
for x in (340, 416): p.ellipse((x - 27, 385, x + 27, 439), outline=(255, 255, 255), width=14); p.arc((x - 27, 326, x + 70, 480), 180, 262, fill=(255, 255, 255), width=14)   # 66
for name, s in (("Icon.png", 57), ("Icon@2x.png", 114), ("Icon-Small.png", 29), ("Icon-Small@2x.png", 58)): g.resize((s, s), Image.LANCZOS).save(f"{d}/{name}")
for name, w, h in (("Default.png", 320, 480), ("Default@2x.png", 640, 960), ("Default-568h@2x.png", 640, 1136)): Image.new("RGB", (w, h), (255, 255, 255)).save(f"{d}/{name}")
