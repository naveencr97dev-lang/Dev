# Recon map: book reader for PDF and EPUB (iOS)

Scope: import a PDF or EPUB book from the internet or Files, find it in a library, read it, mark it up, come back to the same page.
For: the owner's own app, a new SwiftUI project separate from Auction XI.
Date: 2026-12-23

Clean-room: features and flows only. No code, logos, artwork or copy from the apps studied.
Built from public sources; none of the apps was installed or run, so unseen states are not recorded.

## Sources

| # | App | Source | Notes |
|---|---|---|---|
| 1 | Yomu | https://apps.apple.com/us/app/yomu-ebook-reader/id562211012 | Listing and screenshots. The support site refused access (403) |
| 2 | PDFgear | https://apps.apple.com/us/app/pdf-gear-pdf-editor-reader/id6465897558 | Listing and screenshots |
| 3 | PDFgear | https://www.pdfgear.com/ios-user-guide/intro-to-pdfgear-ios.htm | Feature list |
| 4 | PDFgear | https://www.pdfgear.com/ios-user-guide/view-pdf-ios.htm | View modes, dark mode |
| 5 | PDFgear | https://www.pdfgear.com/ios-user-guide/navigate-in-pdf-ios.htm | Navigation |
| 6 | GoodReader | https://apps.apple.com/us/app/goodreader-pdf-editor-viewer/id777310222 | Listing and screenshots |
| 7 | GoodReader | https://www.goodreader.com/pdf-buttons-controls | Reader controls |
| 8 | GoodReader | https://goodreader.com/how-to-crop-a-pdf | Margin crop |
| 9 | GoodReader | https://goodreader.com/user-manual/pdf-reflow | Reflow and its limits |
| 10 | All four | Apple customer-reviews feed (US) | 775 reviews, see `fixes.md` |
| 11 | Kindle | https://apps.apple.com/us/app/amazon-kindle-reading-app/id302584613 | Listing and screenshots. The Send to Kindle page failed to load (503) |
| 12 | Readium | https://github.com/readium/swift-toolkit | Open-source EPUB engine, feature table |

## Core loop

Open the app, tap the current book, land on the exact page, read, leave.

## Screens

| ID | Screen | How to reach | Key components | Seen in |
|---|---|---|---|---|
| S01 | Library | Launch | Cover, title, author, search, add button, multi-select | Yomu |
| S02 | Folders and tags | S01 | Folder list, tag list, sort menu | Yomu |
| S03 | Import | S01 add, Share/Open In from Safari, or paste a link | System file picker, link field, download progress | File import: all. Link field: ours |
| S04 | Reader | Tap a book | Page, auto-hiding bars, page position | All |
| S05 | Reader display sheet | S04 | Both: page/scroll mode, page colour. EPUB: font, size, spacing, margins. PDF: crop, fit width | Kindle, Yomu, GoodReader |
| S06 | Contents, bookmarks, annotations | S04 | One panel with three lists | GoodReader |
| S07 | Page thumbnails / go to page | S04 | Grid, page-number field | GoodReader, PDFgear |
| S08 | Find in book | S04 | Field, results | PDFgear, GoodReader |
| S09 | Selection menu and note editor | Select text in S04 | Highlight, look up, note, copy | Kindle, Yomu (not for PDF) |
| S10 | Book details | S01 row menu | Edit title, author, cover | Yomu |
| S11 | Settings | S01 | Appearance, sync | PDFgear |
| S12 | Notebook | S04 or S10 | Every highlight and note in one book, export | Kindle |

States to design although not seen: empty library, importing, damaged file, password-protected
file, scanned PDF with no text, no search results.

## Flows

Tap counts are targets for our app, not measurements of the originals.

```
F01 Resume reading       S01 -> S04                           target: 1 tap
F02 Add a book           S01 -> S03 -> S01                    target: 3 taps
    from Safari: download, Share, choose our app
    from a link: paste, download, add
    edge: duplicate, password, damaged, very large file, many files at once, copy-protected EPUB,
          link that opens a web page instead of a file
F03 Highlight            S04 select -> colour                 target: 1 tap after selecting
    edge: scanned page with no text, selection across two pages
F04 Jump and come back   S04 -> S06/S07/S08 -> S04 -> Back    target: Back always restores the page
F05 Lock the page        S04 -> lock                          target: 1 tap
    edge: stray touch, rotation, app sent to background
F06 Trim margins         S04 -> S05 -> crop                   target: 2 taps, remembered per book
```

## Inferred data model

```
Book        id, format (pdf | epub), title, author, fileName, fileHash, pageCount, addedAt, lastOpenedAt, folderId
Position    bookId, locator, progress, updatedAt
            locator is page + offset + zoom for PDF, and chapter + place in text for EPUB
ViewPrefs   bookId, mode (page | scroll | two-page), pageColour
            PDF: cropOdd, cropEven, coverOffset. EPUB: font, size, lineSpacing, margins
Bookmark    id, bookId, locator, label, createdAt
Highlight   id, bookId, locator, quote, colour, note, createdAt
Folder, Tag id, name
```

Confidence: Book, Folder, Tag, Bookmark and Highlight high (visible or documented).
Position and ViewPrefs are our design. Separate odd/even crop is documented by GoodReader.

## Out of scope

Bookstore and copy-protected (DRM) books (licensing), including books bought from Kindle, PDF text editing, forms, signing, conversion, AI chat.

## Size

12 screens, 6 flows, 7 entities. Size: M, larger than the PDF-only plan. Hard parts:

1. Keeping the exact position through rotation, zoom and mode changes.
2. Fast, sharp pages on very large and scanned files.
3. Two engines behind one reader screen, so both formats feel the same.
4. Reflow for PDF. GoodReader itself calls its version experimental, so it is not in the first version.

## Engine proposal

- **PDF:** Apple's PDFKit. Built in; it covers selection, search, outline and highlights.
- **EPUB:** Readium Swift Toolkit. Its table lists pagination, scrolling, search and highlighting for
  reflowable EPUB. It needs iOS 15 and Xcode 16.4 or later, so check the Codemagic Xcode version.
- **Why not Readium for both:** its table lists PDF highlighting as "want to do", not done. PDF
  highlights are the main gap we want to fill.
