"""Draws the app icon and the PDF used by the app tests. Run from pdf-reader/: python3 tools/make_samples.py"""
from PIL import Image, ImageDraw
from reportlab.lib.pagesizes import A5
from reportlab.pdfgen import canvas

S = 1024
img = Image.new("RGB", (S, S), (22, 56, 74))
d = ImageDraw.Draw(img)
paper, line = (247, 243, 233), (22, 56, 74)
d.polygon([(512, 330), (200, 270), (200, 720), (512, 780)], fill=paper)
d.polygon([(512, 330), (824, 270), (824, 720), (512, 780)], fill=(226, 219, 203))
d.line([(512, 330), (512, 780)], fill=line, width=10)
d.polygon([(690, 296), (760, 282), (760, 520), (725, 484), (690, 533)], fill=(205, 84, 58))
img.save("Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png")

W, H = A5
c = canvas.Canvas("Tests/Samples/sample.pdf", pagesize=A5, invariant=1)
c.setTitle("The Lighthouse Notes")
c.setAuthor("Folio Tests")
for p in range(30):
    if p % 10 == 0:
        c.bookmarkPage(f"c{p}")
        c.addOutlineEntry(f"Part {p // 10 + 1}", f"c{p}", 0)
    left = 90 if p % 2 == 0 else 60
    c.setFont("Times-Bold", 14)
    c.drawString(left, H - 90, f"Page {p + 1}")
    c.setFont("Times-Roman", 10)
    for i in range(28):
        c.drawString(left, H - 120 - i * 14, f"Line {i + 1}: the keeper of page {p + 1} lit the lamp at dusk.")
    c.showPage()
c.save()
