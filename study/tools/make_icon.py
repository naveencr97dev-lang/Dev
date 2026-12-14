"""Generate the Recall app icon: two stacked index cards on an indigo field.

Run from study/:  python3 tools/make_icon.py
"""
from PIL import Image, ImageDraw

S = 1024
img = Image.new("RGB", (S, S), (88, 86, 214))
d = ImageDraw.Draw(img)
# Back card (tilted look by offset), then front card.
d.rounded_rectangle([250, 250, 790, 610], radius=48, fill=(160, 158, 240))
d.rounded_rectangle([200, 380, 824, 780], radius=52, fill=(255, 255, 255))
# Three text lines on the front card.
for i, w in enumerate([420, 340, 260]):
    y = 480 + i * 80
    d.rounded_rectangle([280, y, 280 + w, y + 36], radius=18, fill=(88, 86, 214) if i == 0 else (205, 204, 240))
img.save("Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
print("icon written")
