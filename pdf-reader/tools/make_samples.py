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

# A book with long chapters and one very short one, so reading spans many pages.
import zipfile

WORDS = "the tide came in slowly and the keeper counted every wave against the old stone wall while gulls turned over the harbour".split()


def chapter(n, paragraphs):
    body = "".join(
        f"<p>Paragraph {n}.{i + 1}. " + " ".join(WORDS[(i * 7 + k * 3) % len(WORDS)] for k in range(60)) + ".</p>"
        for i in range(paragraphs)
    )
    return f'<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter {n}</title></head><body><h1>Chapter {n}</h1>{body}</body></html>'


def scanned(n):
    """A chapter as bad print conversions make it: a paragraph for every line, with page headers and split words."""
    lines = []
    for page in range(12):
        for k in range(7):
            lines += ["The keeper lit the lamp before the storm came in, and the old",
                      "house shook while he sat watching the water with his extraordi-",
                      f"nary patience until morning number {page}.{k} came at last."]
        lines.insert(len(lines) - 1, f"0{n} (043-92B) part two 8/14/03 9:17 AM Page {page + 70}")
    return ('<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>Scan</title></head><body>'
            + "\n".join(f"<p>{x}</p>" for x in lines) + "</body></html>")


def make_epub(path, title, chapters):
    ids = range(1, len(chapters) + 1)
    files = {
        "META-INF/container.xml": '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
        "OEBPS/content.opf": '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">folio-' + title + '</dc:identifier><dc:title>' + title + '</dc:title><dc:language>en</dc:language></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
        + "".join(f'<item id="c{n}" href="c{n}.xhtml" media-type="application/xhtml+xml"/>' for n in ids)
        + "</manifest><spine>" + "".join(f'<itemref idref="c{n}"/>' for n in ids) + "</spine></package>",
        "OEBPS/nav.xhtml": '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>'
        + "".join(f'<li><a href="c{n}.xhtml">Chapter {n}</a></li>' for n in ids) + "</ol></nav></body></html>",
        **{f"OEBPS/c{n}.xhtml": text for n, text in zip(ids, chapters)},
    }
    with zipfile.ZipFile(path, "w") as z:
        z.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip")
        for name, text in files.items():
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, text)


make_epub("Tests/Samples/long.epub", "The Long Tide", [chapter(1, 25), chapter(2, 40), chapter(3, 1), chapter(4, 25)])
make_epub("Tests/Samples/scanned.epub", "The Scanned Light", [scanned(1), chapter(2, 10)])
