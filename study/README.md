# Recall

A personal iOS study app built on evidence-based learning techniques. Import PDF books, read them in
the app, turn what matters into flashcards, and review them with spaced repetition.

## What it does

**Study (L1)**
- **Today:** cards to review now (due + new), Start review, books you're reading, streak, time read
  today, cards reviewed today, recall % over 30 days, weak spots.
- **Cards:** every card, searchable and grouped by source. Edit, delete or reset a card.
- **Review:** type (or think) your answer first, reveal, then grade Again / Hard / Good / Easy.
  Each button shows when you'll see the card again. Cards from different books are mixed
  (interleaving). Missed cards return before the session ends.
- **Scheduling:** FSRS-4.5 with default weights, target recall 85 / 90 / 95%, new-cards-a-day limit.
- A starter deck ("How to learn anything") and a sample EPUB book are added on first launch.

**Reading (v0.2): the features most reading apps share**
- **Library:** covers in a grid (sorted by recent, title or progress), decks below. Import PDFs and
  DRM-free EPUBs from Files, or send one from another app (Share › Recall). Long-press a book to
  rename or delete it. "Add sample book" in the + menu.
- **EPUB reader:** chapter by chapter, scrolling; remembers your place to the line. Themes (auto,
  light, sepia, gray, dark), text size, font (original, serif, sans, rounded), line spacing,
  margins, justify. Book links work; web links open in Safari; a "Next: chapter" button ends each
  chapter.
- **PDF reader:** scroll or page-turn mode, go to page, contents from the PDF outline.
- **Both:** contents / bookmarks / highlights panel, highlights in 5 colours with notes (tap the
  highlighter for yellow, hold for others), search inside the book, bookmarks, Make a card from the
  selected text, the system's Look Up / Translate on selections, reading time.

**Study upgrades (v0.3), from reading Anki's open-source scheduler** (see `docs/RESEARCH.md`)
- **Fill in the blank:** in the card editor, pick Fill in the blank and tap the words to hide.
  One card per blank (or one card for all); blanks of the same passage show one per day.
- **Undo** the last answers in review.
- **Leeches:** a card forgotten 8 times (then every 4 more) is suspended or flagged, with a notice
  to rewrite it. Suspend or unsuspend any card in its editor.
- **Spread review dates** (fuzz) so cards learned together don't stay bunched.
- Cards tab filter: due today, suspended, leeches, fill in the blank.

Data is stored on the device only: `Application Support/Recall/study.json` (schema 2; schema 1 files load with
defaults for the new fields), and books in `Application Support/Recall/Books/` (PDFs as files,
EPUBs unpacked into folders, covers as JPEGs).

## Layout

| Path | What |
|---|---|
| `Sources/Core/` | Engine, Foundation only: models, FSRS, queue and stats (`StudyData`), JSON save, ZIP + DEFLATE reader, EPUB parser, book search, reader CSS |
| `Sources/App/` | SwiftUI app: `StudyStore` (saves to disk), screens in `Views/` |
| `Resources/reader.js` | Script injected into EPUB pages: look, highlights, selection, find, progress |
| `Resources/SampleBook.epub` | The bundled sample book |
| `Info.plist` | Document types so other apps can send PDFs/EPUBs (merged with the generated plist) |
| `docs/RESEARCH.md` | What was learned from Anki and reading apps, and what was built from it |
| `Tests/CoreTests/` | Engine tests; `Fixtures/` holds EPUBs and DEFLATE streams made by `tools/make_epubs.py` |
| `project.yml` | XcodeGen project (iOS 17+, iPhone, portrait) |
| `tools/typecheck.sh` | Type-checks the whole app on Linux against stubs in `tools/stubs/` |
| `tools/make_icon.py` | Draws the app icon |
| `tools/make_epubs.py` | Builds the test EPUBs, DEFLATE fixtures and the sample book |

## Checks (no Mac)

```
cd study && swift test          # engine tests
study/tools/typecheck.sh        # whole app, from the repo root
```

## Build

Codemagic workflow **"Recall unsigned IPA"** (`codemagic.yaml` at the repo root), then sign and
install the IPA with Signulous.

## Roadmap

- L2: YouTube links, embedded player, chapter auto-pause with recall checks.
- L3: AI-made cards and recall gap-checking for PDFs.
- L4: YouTube transcripts with AI, Feynman write-up feedback, more stats.
- L5: widget, due-review notifications, OCR for scanned PDFs.
- Reader later: paged (swipe) mode for EPUB, tap-to-hide bars, PDF dark mode, reading goals.
