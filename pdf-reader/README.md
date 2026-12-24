# Folio

A personal PDF and EPUB book reader for iPhone and iPad (iOS 17+). No account, no store, no ads and
no third-party libraries.

## What it does

- **Add books:** from Files (one or many), by sharing from Safari or another app, or from a direct
  link. The real file type is checked, duplicates are spotted, and copy-protected books are refused.
- **Library:** covers, search, sorting, folders by subject (a book can be in several), finished books, and Recently Deleted (30 days).
- **Read:** pages or scrolling, page colours, contents, go to page, search, bookmarks, page lock, and
  a Back button after every jump. EPUB: font, size, spacing, margins. PDF: trim margins, passwords.
- **PDFs as text:** a PDF of 40 pages or more that is mostly words opens as flowing text, laid out for the screen like
  an EPUB. Paragraphs are put back together, page headers and numbers left out, and pictures kept. The original pages are
  one tap away (Aa), with the same place, bookmarks and highlights. Tables and complex layouts read best as original pages.
- **Marks saved in a PDF by other apps** aren't shown. Only your own highlights are, and the file isn't changed.
- **Repair broken text:** EPUBs converted from print often have a paragraph for every line, with page numbers
  and headers in the text. Folio joins the lines and hides the rest as you read. Sound books aren't touched,
  and it can be turned off per book.
- **Mark up:** highlights in five colours with notes, in both formats, and export as text.
- **Your place** is saved exactly. In EPUBs it stays put when the font or screen size changes.

## How your data is kept

```
Application Support/Folio/
  settings.json
  Books/<id>/original.pdf|epub    never changed
  Books/<id>/book.json            details, place, bookmarks, highlights
  Books/<id>/book.previous.json   the save before that
  Trash/<id>/
```

- A damaged save falls back to the one before it and is set aside, never overwritten. It affects one
  book only. A library that can't be read is left alone.
- **Backup:** in Settings, save the whole library as one ZIP file, or choose a folder (iCloud Drive is best)
  that Folio backs up to once a day. iOS may refuse folders to apps signed again with another certificate, so
  the file is the sure way. Restoring merges: marks from both sides are kept and the newest edit wins. Deleting the app
  deletes its library, so set this up first.
- `book.json` has a version number. To change the format, raise `Book.currentSchema`, add a step to
  `BookFile.migrate`, and read new fields with `decodeIfPresent`.

## Layout

| Path | What |
|---|---|
| `Sources/Core/` | Foundation only: book model, storage and backup (`Shelf`), EPUB and ZIP readers, search, styles |
| `Sources/App/` | `Library` (app state), `Reader` with `PDFReader`, `EPUBReader` and `PDFTextReader` (a PDF laid out again by Core's `PrintReflow`), screens in `Views/` |
| `Resources/reader.js` | Runs inside EPUB chapters: pages, places, highlights |
| `Resources/tidy.js` | Repairs broken EPUB text on screen, without changing any of it, so places stay exact |
| `Tests/CoreTests` | Engine tests, run anywhere |
| `Tests/AppTests` | Both readers on a simulator: exact place, rotation, trimming, highlights |
| `Tests/UITests` | Uses the app like a reader and takes screenshots |
| `replica/` | Research on Kindle, Yomu, PDFgear and GoodReader |

The ZIP and EPUB readers started in the Recall app (`study/` on another branch).

## Checks

```
cd pdf-reader && swift test
D=$(mktemp -d); FOLIO_CSS_DIR=$D swift test --filter CSSTests && node tools/reader_test.js $D && node tools/tidy_test.js $D
```

Pushing a change here runs the "Folio" workflow on GitHub: all tests on a simulator, plus an unsigned IPA.

## Build

Get `Folio-unsigned.ipa` from the GitHub run, or from the Codemagic workflow "Folio unsigned IPA". Sign it
with Signulous. Keep the same bundle ID when updating, or iOS treats it as a new, empty app.

## Not done yet

iCloud sync between devices, time left in chapter, text recognition for scanned PDFs, read aloud.
