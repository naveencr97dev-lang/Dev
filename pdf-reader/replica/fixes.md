# What users dislike, and what we fix

Sample: 475 US App Store reviews pulled 2026-12-23 from Apple's public feed: Yomu 195,
PDFgear 180, GoodReader 100. One store only, and some feed pages failed to load. Only 2 of the
GoodReader reviews are from the last six months, so treat its complaints as possibly fixed.
Keyword matching was used to find themes; the counts below were then read by hand.
Quotes are verbatim. Links go to each app's review page, because the feed gives no link per review.

- Yomu: https://apps.apple.com/us/app/id562211012?see-all=reviews
- PDFgear: https://apps.apple.com/us/app/id6465897558?see-all=reviews
- GoodReader: https://apps.apple.com/us/app/id777310222?see-all=reviews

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

## Fix plan

| # | Fix | Size | Evidence |
|---|---|---|---|
| 1 | Select, highlight and note inside PDFs | M | Finding 1 |
| 2 | Never lose the page: exact restore, page lock, Back after jumps | M | Finding 2 |
| 3 | Fit width and margin crop, remembered per book | S | Finding 1 |
| 4 | Save every highlight at once | S | Finding 2 |
| 5 | Two-page view that respects the cover | S | Finding 2 |
| 6 | No forced ratings, no ads | S | Finding 3 |

## Angle

For people whose books are PDFs, a reader that treats a PDF like a real book: a proper library,
highlights that work, and it never loses your page.
