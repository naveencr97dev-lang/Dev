"""Build EPUB files for tests and the app's bundled sample book.

Run from study/:  python3 tools/make_epubs.py
Writes:
  Tests/CoreTests/Fixtures/epub3.epub   EPUB 3: nav document, cover-image, subfolder, encoded href
  Tests/CoreTests/Fixtures/epub2.epub   EPUB 2: NCX contents only, <meta name="cover">
  Tests/CoreTests/Fixtures/deflate-*.bin + plain.txt   raw DEFLATE streams (stored, fixed, dynamic)
  Resources/SampleBook.epub             "How to Learn Anything", a short sample book
"""
import io, zipfile, zlib, random
from PIL import Image, ImageDraw

FIX = "Tests/CoreTests/Fixtures/"

def png(w, h, color, label=None):
    img = Image.new("RGB", (w, h), color)
    if label:
        d = ImageDraw.Draw(img)
        d.rectangle([w * 0.1, h * 0.35, w * 0.9, h * 0.37], fill=(255, 255, 255))
        d.rectangle([w * 0.1, h * 0.42, w * 0.7, h * 0.44], fill=(255, 255, 255))
    b = io.BytesIO()
    img.save(b, "PNG")
    return b.getvalue()

def write_epub(path, files):
    with zipfile.ZipFile(path, "w") as z:
        z.writestr(zipfile.ZipInfo("mimetype"), "application/epub+zip", compress_type=zipfile.ZIP_STORED)
        for name, data in files.items():
            z.writestr(name, data, compress_type=zipfile.ZIP_DEFLATED)

CONTAINER = """<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>"""

def chapter(title, paras):
    body = "".join(f"<p>{p}</p>\n" for p in paras)
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>{title}</title><style>p {{ text-indent: 1.2em; }}</style></head>
<body><h1 id="top">{title}</h1>
{body}</body></html>"""

# ---------- Test fixtures ----------

def epub3():
    opf = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">test-3</dc:identifier>
    <dc:title>Test Book Three</dc:title>
    <dc:creator>Ada Writer</dc:creator>
    <dc:creator>Ben Editor</dc:creator>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>
    <item id="c1" href="text/chapter%20one.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>"""
    nav = """<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
<nav epub:type="toc"><ol>
  <li><a href="text/chapter%20one.xhtml">Chapter&nbsp;One</a>
    <ol><li><a href="text/chapter%20one.xhtml#part2">Part <b>Two</b></a></li></ol></li>
  <li><a href="text/ch2.xhtml">Chapter Two</a></li>
</ol></nav></body></html>"""
    big = " ".join(f"Sentence {i} about memory and recall." for i in range(400))
    write_epub(FIX + "epub3.epub", {
        "META-INF/container.xml": CONTAINER,
        "OEBPS/content.opf": opf,
        "OEBPS/nav.xhtml": nav,
        "OEBPS/images/cover.png": png(60, 90, (88, 86, 214)),
        "OEBPS/text/chapter one.xhtml": chapter("Chapter One", ["Spaced <i>rep</i>etition works.", big]),
        "OEBPS/text/ch2.xhtml": chapter("Chapter Two", ["Active recall &amp; testing. Recall again, RECALL."]),
    })

def epub2():
    opf = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>Old Style Book</dc:title><meta name="cover" content="cov"/>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="cov" href="cover.png" media-type="image/png"/>
    <item id="a" href="a.html" media-type="application/xhtml+xml"/>
    <item id="b" href="b.html" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx"><itemref idref="a"/><itemref idref="b"/></spine>
</package>"""
    ncx = """<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>
  <navPoint id="p1"><navLabel><text>First</text></navLabel><content src="a.html"/>
    <navPoint id="p2"><navLabel><text>First, inner</text></navLabel><content src="a.html#x"/></navPoint>
  </navPoint>
  <navPoint id="p3"><navLabel><text>Second</text></navLabel><content src="b.html"/></navPoint>
</navMap></ncx>"""
    write_epub(FIX + "epub2.epub", {
        "META-INF/container.xml": CONTAINER,
        "OEBPS/content.opf": opf,
        "OEBPS/toc.ncx": ncx,
        "OEBPS/cover.png": png(30, 45, (200, 60, 60)),
        "OEBPS/a.html": chapter("First", ["Alpha."]),
        "OEBPS/b.html": chapter("Second", ["Beta."]),
    })

def deflate_streams():
    random.seed(7)
    words = ["recall", "memory", "space", "card", "book", "page", "learn", "the", "a", "of"]
    text = " ".join(random.choice(words) for _ in range(30000)).encode()
    text += bytes(random.getrandbits(8) for _ in range(5000))  # incompressible tail
    open(FIX + "plain.txt", "wb").write(text)
    for name, level, strategy in [("stored", 0, zlib.Z_DEFAULT_STRATEGY), ("fixed", 6, zlib.Z_FIXED),
                                  ("dynamic", 9, zlib.Z_DEFAULT_STRATEGY)]:
        c = zlib.compressobj(level, zlib.DEFLATED, -15, 9, strategy)
        open(FIX + f"deflate-{name}.bin", "wb").write(c.compress(text) + c.flush())

# ---------- Sample book for the app ----------

SAMPLE = [
    ("Why rereading fails", [
        "Most people study by reading the same pages again. It feels productive: the words look familiar, and familiarity feels like knowing.",
        "But recognising something is not the same as recalling it. When the book is closed and the question comes, the familiar feeling is gone.",
        "Psychologists call this the illusion of competence. The fix is simple and uncomfortable: practise pulling the answer out of your own memory.",
    ]),
    ("Active recall", [
        "Active recall means answering from memory before you check. Close the book, ask yourself what the page said, and say or write the answer.",
        "Every effortful retrieval makes the memory stronger and easier to find next time. This is the testing effect, one of the most replicated findings in learning research.",
        "Try it now: highlight a sentence in this chapter, then use Make a card to turn it into a question you must answer tomorrow.",
    ]),
    ("Spaced repetition", [
        "Memories fade along a forgetting curve. Each time you recall something just before you would forget it, the curve flattens and the next gap can be longer.",
        "Recall schedules your cards with FSRS, a model that predicts when each card will slip below ninety percent recall and shows it to you then.",
        "Short daily sessions beat long ones. Ten minutes of review every day will carry thousands of facts.",
    ]),
    ("Interleaving and elaboration", [
        "Interleaving means mixing topics in one session. It feels harder than doing one topic in a block, and that difficulty is what makes it work.",
        "Elaboration means asking why and how, and linking each new idea to something you already know. A memory with many hooks is easier to retrieve.",
    ]),
    ("The Feynman technique", [
        "Explain the idea in plain words, as if to a twelve-year-old. Wherever you reach for jargon or wave your hands, you have found a gap.",
        "Go back to the source, fill the gap, and explain it again. Then teach it to someone: preparing to teach is one of the best ways to learn.",
    ]),
]

def sample_book():
    items, spine, navli = [], [], []
    files = {"META-INF/container.xml": CONTAINER}
    for i, (title, paras) in enumerate(SAMPLE, 1):
        name = f"ch{i}.xhtml"
        files["OEBPS/" + name] = chapter(title, paras)
        items.append(f'<item id="c{i}" href="{name}" media-type="application/xhtml+xml"/>')
        spine.append(f'<itemref idref="c{i}"/>')
        navli.append(f'<li><a href="{name}">{title}</a></li>')
    cover = Image.new("RGB", (600, 900), (88, 86, 214))
    d = ImageDraw.Draw(cover)
    d.rounded_rectangle([90, 330, 510, 600], radius=30, fill=(255, 255, 255))
    for j, w in enumerate([300, 240, 180]):
        d.rounded_rectangle([140, 380 + j * 60, 140 + w, 404 + j * 60], radius=12,
                            fill=(88, 86, 214) if j == 0 else (205, 204, 240))
    b = io.BytesIO(); cover.save(b, "JPEG", quality=85)
    files["OEBPS/cover.jpg"] = b.getvalue()
    files["OEBPS/nav.xhtml"] = f"""<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head>
<body><nav epub:type="toc"><ol>{''.join(navli)}</ol></nav></body></html>"""
    files["OEBPS/content.opf"] = f"""<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">recall-sample-1</dc:identifier>
    <dc:title>How to Learn Anything</dc:title><dc:creator>Recall</dc:creator><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>
    {''.join(items)}
  </manifest>
  <spine>{''.join(spine)}</spine>
</package>"""
    write_epub("Resources/SampleBook.epub", files)

epub3(); epub2(); deflate_streams(); sample_book()
print("written")
