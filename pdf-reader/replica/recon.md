# Recon map: PDF book reader (iOS)

Scope: import a PDF book, find it in a library, read it, mark it up, come back to the same page.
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
| 10 | All three | Apple customer-reviews feed (US) | 475 reviews, see `fixes.md` |

## Core loop

Open the app, tap the current book, land on the exact page, read, leave.

## Screens

| ID | Screen | How to reach | Key components | Seen in |
|---|---|---|---|---|
| S01 | Library | Launch | Cover, title, author, search, add button, multi-select | Yomu |
| S02 | Folders and tags | S01 | Folder list, tag list, sort menu | Yomu |
| S03 | Import | S01 add, or Share/Open In | System file picker | All |
| S04 | Reader | Tap a book | Page, auto-hiding bars, page position | All |
| S05 | Reader display sheet | S04 | Page/scroll mode, day/night, crop | Yomu, GoodReader |
| S06 | Contents, bookmarks, annotations | S04 | One panel with three lists | GoodReader |
| S07 | Page thumbnails / go to page | S04 | Grid, page-number field | GoodReader, PDFgear |
| S08 | Find in book | S04 | Field, results | PDFgear, GoodReader |
| S09 | Highlight and note editor | Select text in S04 | Quote, note field, save | Yomu (not for PDF) |
| S10 | Book details | S01 row menu | Edit title, author, cover | Yomu |
| S11 | Settings | S01 | Appearance, sync | PDFgear |

States to design although not seen: empty library, importing, damaged file, password-protected
file, scanned PDF with no text, no search results.

## Flows

Tap counts are targets for our app, not measurements of the originals.

```
F01 Resume reading       S01 -> S04                           target: 1 tap
F02 Add a book           S01 -> S03 -> S01                    target: 3 taps
    edge: duplicate, password, damaged, very large file, many files at once
F03 Highlight            S04 select -> colour                 target: 1 tap after selecting
    edge: scanned page with no text, selection across two pages
F04 Jump and come back   S04 -> S06/S07/S08 -> S04 -> Back    target: Back always restores the page
F05 Lock the page        S04 -> lock                          target: 1 tap
    edge: stray touch, rotation, app sent to background
F06 Trim margins         S04 -> S05 -> crop                   target: 2 taps, remembered per book
```

## Inferred data model

```
Book        id, title, author, fileName, fileHash, pageCount, addedAt, lastOpenedAt, folderId
Position    bookId, pageIndex, offset, zoom, updatedAt
ViewPrefs   bookId, mode (page | scroll | two-page), cropOdd, cropEven, appearance, coverOffset
Bookmark    id, bookId, pageIndex, label, createdAt
Highlight   id, bookId, pageIndex, rects, quote, colour, note, createdAt
Folder, Tag id, name
```

Confidence: Book, Folder, Tag, Bookmark and Highlight high (visible or documented).
Position and ViewPrefs are our design. Separate odd/even crop is documented by GoodReader.

## Out of scope

Bookstore and DRM books (licensing), PDF text editing, forms, signing, conversion, AI chat.

## Size

11 screens, 6 flows, 7 entities. Size: M. Hard parts:

1. Keeping the exact position through rotation, zoom and mode changes.
2. Fast, sharp pages on very large and scanned files.
3. Reflow. GoodReader itself calls its version experimental, so it is not in the first version.
