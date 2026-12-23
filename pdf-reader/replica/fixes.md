# What users dislike, and what we fix

Sample: 775 US App Store reviews pulled 2026-12-23 from Apple's public feed: Yomu 195,
PDFgear 180, GoodReader 100, Kindle 300. One store only, and some feed pages failed to load. Only 2 of the
GoodReader reviews are from the last six months, so treat its complaints as possibly fixed.
Keyword matching was used to find themes; the counts below were then read by hand.
Quotes are verbatim. Links go to each app's review page, because the feed gives no link per review.

- Yomu: https://apps.apple.com/us/app/id562211012?see-all=reviews
- PDFgear: https://apps.apple.com/us/app/id6465897558?see-all=reviews
- GoodReader: https://apps.apple.com/us/app/id777310222?see-all=reviews
- Kindle: https://apps.apple.com/us/app/id302584613?see-all=reviews

## Findings

1. **Yomu treats PDF as second class.** 25 reviews mention PDF. At least 8 of them say text
   cannot be selected, copied, highlighted or annotated.
   - "It's weird that PDF annotation/highlights and notes are not supported." (1 star, 2025-04-01)
   - "Very good feature set, but pdf support is minimal." (4 stars, 2024-12-08)
   - "Please make a fit to width for PDF's so I can read on my phone better." (4 stars, 2024-12-12)
2. **PDFgear is an editor first, and unstable.** Its low ratings are mostly freezes, crashes and
   lost edits.
   - "I lost all my changes." (1 star, 2026-08-10)
   - "It just keeps scrolling to the top of my textbooks. It should not be so sensitive to a stray
     screen contact." (2 stars, 2026-08-31)
   - "Doesn't properly take into account cover pages so two page spreads are offset" (1 star, 2026-11-01)
3. **PDFgear's rating may be inflated.** 5 reviewers (January to August 2025) say the app made
   them leave a review.
   - "The fact that it forces you to "rate 5 star" without any way out of it." (4 stars, 2025-01-28)
4. **GoodReader has the right reading tools in a dated interface.** Crop, page lock and reflow are
   all there, but reviewers disliked the 2019 redesign.
   - "The new version's design and user interface is worse in nearly every measurable way."
     (1 star, 2019-03-20)

5. **Kindle has the best reading features, wrapped in a store.** Reviewers complain about slower
   highlighting, promotions in the library, and layout bugs after recent updates.
   - "It should not require 3 clicks to apply yellow highlighting" (1 star, 2025-09-11)
   - "I don't want ads in my library." (3 stars, 2026-06-16)
   - "Every time I use it, I have to readjust the margins and text size." (1 star, 2026-12-08)
   - "Please add an option to disable pinch-to-resize text size. I frequently trigger it
     accidentally, interrupting my reading." (4 stars, 2026-12-21)
   Few of these reviews discuss reading your own PDF or EPUB files, so this sample says little about
   how well Kindle handles them.

## Fix plan

| # | Fix | Size | Evidence |
|---|---|---|---|
| 1 | Select, highlight and note in PDF and EPUB, one tap to highlight | M | Findings 1 and 5 |
| 2 | Never lose the page: exact restore, page lock, Back after jumps | M | Finding 2 |
| 3 | Fit width and margin crop, remembered per book | S | Finding 1 |
| 4 | Save every highlight at once | S | Finding 2 |
| 5 | Two-page view that respects the cover | S | Finding 2 |
| 6 | No forced ratings, ads or store | S | Findings 3 and 5 |
| 7 | Remember text size and margins; allow locking them | S | Finding 5 |

## Angle

For people who already have their own PDF and EPUB books: Kindle-style reading without the store.
A proper library, highlights that work in both formats, and it never loses your page.
