# Recall

A personal iOS study app built on evidence-based learning techniques. Import PDF books, read them in
the app, turn what matters into flashcards, and review them with spaced repetition.

## What it does (L1)

- **Today:** cards to review now (due + new), Start review, books you're reading, streak, cards
  reviewed today, recall % over 30 days, weak spots.
- **Library:** import PDFs from Files (several at once) or make a plain deck. Each book shows the
  page you're on and how far you've read.
- **Reader:** PDFKit reader that remembers your page. Tap the page counter to jump. **Make a card**
  copies any text you've selected into the answer and records the page.
- **Cards:** every card, searchable and grouped by source. Edit, delete or reset a card.
- **Review:** type (or think) your answer first, reveal, then grade Again / Hard / Good / Easy.
  Each button shows when you'll see the card again. Cards from different books are mixed
  (interleaving). Missed cards return before the session ends.
- **Scheduling:** FSRS-4.5 with default weights, target recall 85 / 90 / 95%, new-cards-a-day limit.
- A starter deck ("How to learn anything") is added on first launch.

Data is stored on the device only: `Application Support/Recall/study.json` and the PDFs in
`Application Support/Recall/Books/`.

## Layout

| Path | What |
|---|---|
| `Sources/Core/` | Engine, Foundation only: models, FSRS, queue and stats (`StudyData`), JSON save |
| `Sources/App/` | SwiftUI app: `StudyStore` (saves to disk), screens in `Views/` |
| `Tests/CoreTests/` | Engine tests |
| `project.yml` | XcodeGen project (iOS 17+, iPhone, portrait) |
| `tools/typecheck.sh` | Type-checks the whole app on Linux against stubs in `tools/stubs/` |
| `tools/make_icon.py` | Draws the app icon |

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
