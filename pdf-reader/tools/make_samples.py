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

# A 48-page printed book, and what its text should be when read as flowing text.
import io
import json
import random

from reportlab.lib.utils import ImageReader
from reportlab.pdfbase.pdfmetrics import stringWidth

VOCABULARY = ("harbour keeper lantern weather evening morning quietly remember through between another captain follow "
              "wooden window letter answer nothing something always never small great turned walked waited stone water "
              "light and the a of in to was his her with for on at by from as it he she they had not but all").split()


def make_book(path, truth_path):
    rnd = random.Random(7)
    W, H, SIZE, PITCH = 432, 648, 11, 14
    TOP, BOTTOM, COLUMN = 80, 578, 312
    c = canvas.Canvas(path, pagesize=(W, H), invariant=1)
    c.setTitle("The Printed Lamp")
    c.setAuthor("Folio Tests")
    truth, state = [], {"page": 0, "y": TOP, "notes": []}

    def left():
        return 66 if state["page"] % 2 == 0 else 54

    def finish():
        for i, note in enumerate(state["notes"]):
            c.setFont("Times-Roman", 8)
            c.drawString(left(), H - 590 - i * 10, note)
        p = state["page"] + 1
        c.setFont("Times-Roman", 9)
        if not state.get("opening"):
            c.drawString(left(), H - 45, f"{p}   THE PRINTED LAMP" if p % 2 == 0 else f"A STORY OF THE COAST   {p}")
        else:
            c.drawCentredString(left() + COLUMN / 2, H - 620, str(p))
        c.showPage()
        state.update(page=state["page"] + 1, y=TOP, notes=[], opening=False)

    def line(text, x, font, size, width=None, last=True):
        words = text.split(" ")
        extra = 0 if last or len(words) < 2 or width is None else (width - stringWidth(text, font, size)) / (len(words) - 1)
        t = c.beginText(x, H - state["y"])
        t.setFont(font, size)
        t.setWordSpace(max(0, extra))
        t.textOut(text)
        c.drawText(t)

    def paragraph(text, indent=18, font="Times-Roman", size=SIZE, pitch=PITCH, inset=0, kind="p"):
        truth.append([kind, text])
        words, first = text.split(" "), True
        while words:
            room = COLUMN - inset - (indent if first else 0)
            row = []
            while words and stringWidth(" ".join(row + [words[0]]), font, size) <= room:
                row.append(words.pop(0))
            # Split the next word when a good part of it fits, as printers do.
            if words and len(words[0]) >= 7 and words[0].isalpha():
                for cut in range(len(words[0]) - 3, 2, -1):
                    if stringWidth(" ".join(row + [words[0][:cut] + "-"]), font, size) <= room:
                        row.append(words[0][:cut] + "-")
                        words[0] = words[0][cut:]
                        break
            if state["y"] > BOTTOM - len(state["notes"]) * 10:
                finish()
            line(" ".join(row), left() + inset + (indent if first else 0), font, size, room, not words)
            state["y"] += pitch
            first = False

    def heading(text, size, gap):
        if state["y"] > BOTTOM - 80:
            finish()
        state["y"] += gap
        truth.append(["h", text])
        c.setFont("Times-Bold", size)
        c.drawCentredString(left() + COLUMN / 2, H - state["y"], text)
        state["y"] += size + 16

    def sentence():
        n = rnd.randint(6, 18)
        s = " ".join(rnd.choice(VOCABULARY) for _ in range(n))
        return s[0].upper() + s[1:] + rnd.choice([".", ".", ".", "?", "!"])

    def prose():
        return " ".join(sentence() for _ in range(rnd.randint(2, 7)))

    picture = Image.new("RGB", (600, 360), (255, 255, 255))
    pd = ImageDraw.Draw(picture)
    pd.ellipse((60, 40, 320, 300), fill=(200, 120, 40))
    pd.rectangle((360, 80, 560, 300), fill=(40, 90, 140))
    for chapter_number in range(1, 5):
        while state["page"] < (chapter_number - 1) * 12 or state["y"] != TOP:
            if state["y"] == TOP:
                for _ in range(3):
                    paragraph(prose())
            finish()
        c.bookmarkPage(f"ch{chapter_number}")
        c.addOutlineEntry(f"Chapter {chapter_number}", f"ch{chapter_number}", 0)
        state["opening"] = True
        state["y"] = TOP + 60
        heading(f"Chapter {chapter_number}", 20, 0)
        if chapter_number == 3:
            # A large first letter and small capitals, as many books open a chapter.
            c.setFont("Times-Bold", 26)
            c.drawString(left(), H - state["y"], "T")
            c.setFont("Times-Roman", 11)
            c.drawString(left() + 58, H - state["y"], "winter was the longest anyone in the harbour could")
            c.setFont("Times-Roman", 6)
            c.drawString(left() + 19, H - state["y"], "HE FIRST")
            state["y"] += PITCH
            paragraph("remember, and it began on a quiet evening with no wind at all, when the keeper walked down to the water and saw nothing but stone and ice.", indent=0)
            truth[-1][1] = "THE FIRST winter was the longest anyone in the harbour could " + truth[-1][1]
        else:
            paragraph(prose(), indent=0)
        if chapter_number == 2:
            # A highlight another app saved in the file. Folio must not show it.
            c.highlightAnnotation("", Rect=(60, H - state["y"], 370, H - state["y"] + 40), QuadPoints=(60, H - state["y"] + 40, 370, H - state["y"] + 40, 60, H - state["y"], 370, H - state["y"]), Color=(0.4, 1, 0.4))
        for k in range(26):
            paragraph(prose())
            if k == 4:
                paragraph("It was a well-known story, and the well-known captain told it again and again to every single visitor who came to the harbour.")
                heading("WHAT THE KEEPER SAW", 11, 10)
                for degree in ("Twenty-six degrees.", "Twenty-seven.", "Twenty-eight.", "The lamp still stood on the table."):
                    paragraph(degree)
            if k == 9:
                state["y"] += 12
                for word in ("Patience", "Weather", "Letters"):
                    paragraph(f"{word} matters. " + prose(), indent=0, size=8, pitch=9.5, inset=22, kind="s")
                    state["y"] += 3
                state["y"] += 12
            if k == 14:
                if state["y"] > 380:
                    finish()
                truth.append(["img", ""])
                c.drawImage(ImageReader(picture), left() + 40, H - state["y"] - 150, 230, 138)
                state["y"] += 175
            if k == 17:
                state["notes"] = ["1 The lamp was first lit in 1874, " + ("in spring.", "in summer.", "in autumn.", "in winter.")[chapter_number - 1]]
                truth.append(["note", state["notes"][0]])
    finish()
    c.save()
    json.dump(truth, open(truth_path, "w"), indent=0, ensure_ascii=False)


make_book("Tests/Samples/book.pdf", "Tests/Samples/book-truth.json")


def printed_lines(path, out):
    """The lines of a PDF the way PDFKit gives them to the app, so the text engine can be tested without a Mac."""
    import pdfplumber
    pages = []
    with pdfplumber.open(path) as pdf:
        for index, page in enumerate(pdf.pages):
            text, lines = "", []
            for l in page.extract_text_lines(return_chars=True, x_tolerance=1.5):
                chars = l["chars"]
                bold, italic = ("Bold" in chars[0]["fontname"]), ("Italic" in chars[0]["fontname"])
                lines.append({"text": l["text"], "start": len(text), "x": round(l["x0"], 2), "y": round(l["top"], 2),
                              "width": round(l["x1"] - l["x0"], 2), "height": round(l["bottom"] - l["top"], 2), "size": round(chars[0]["size"], 2),
                              "styles": [{"start": 0, "length": len(l["text"]), "bold": bold, "italic": italic}] if bold or italic else []})
                text += l["text"] + "\n"
            pictures = [{"file": "p.jpg", "y": round(i["top"], 2), "share": 0.5, "pixelWidth": 600, "pixelHeight": 360} for i in page.images]
            pages.append({"index": index, "width": float(page.width), "height": float(page.height), "text": text, "lines": lines, "pictures": pictures})
    json.dump(pages, open(out, "w"), ensure_ascii=False, separators=(",", ":"))


printed_lines("Tests/Samples/book.pdf", "Tests/CoreTests/Fixtures/book-lines.json")
