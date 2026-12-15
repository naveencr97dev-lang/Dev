# What Recall learned from other apps

Recall copies no code or design from other apps. Where an app is open source, we read its code to
learn **how a behaviour works**, then wrote our own version and tested it. Closed apps (Kindle,
Apple Books, Readwise) can't be inspected, and their binaries are encrypted, so only their public
behaviour is used as a reference.

## Anki (open source, AGPL-3.0, github.com/ankitects/anki)

Read: `rslib/src/scheduler/` (fuzz, leeches, burying, undo) and `rslib/src/cloze.rs`.

| Behaviour | How Anki does it | In Recall (v0.3) |
|---|---|---|
| Interval fuzz | Intervals under 2.5 days are left alone. Above that, they move ±(1 day + 15% of days 2.5–7 + 10% of days 7–20 + 5% beyond 20), picked by a seed from card id + review count so the button preview matches the answer | `FSRS.fuzzDelta` / `fuzzed`; same ranges, checked against Anki's own test table (`AnkiParityTests`). Setting: Spread review dates |
| Leeches | Default threshold 8 lapses, then every half-threshold (8, 12, 16…). Action: suspend or tag | `StudySettings.isLeechLapse`; suspend (default) or just flag. Review shows a notice with Edit |
| Suspend | Suspended cards leave every queue | `Card.suspended`; toggle in the card editor; Cards › Suspended filter |
| Sibling burying | Cards from the same note are hidden for the rest of the day once one is seen | Fill-in-the-blank siblings share `noteID`; one per day in `StudyData.queue` |
| Undo | Undo restores the card and removes the review log entry | Undo button in review (last 20 answers) |
| Cloze deletions | `{{c1::answer::hint}}`; one card per number | `Cloze` parser, one card per number; made by tapping words, no markup to type |

Not taken yet: load balancer (spreads due dates by daily load), FSRS parameter optimisation
from your own history, custom study sessions, image occlusion.

## Reading apps (public behaviour only)

Kindle, Apple Books, KOReader (open source, AGPL) and Readest (open source, AGPL): covers grid,
themes (incl. sepia), font and spacing controls, contents / bookmarks / highlights panel,
highlight colours with notes, search, scroll vs page-turn. Built in v0.2 with our own code.

## Ideas for later

- Daily highlights review (Readwise-style resurfacing of old highlights).
- Swipe page-turn for EPUB; tap to hide the bars.
- Review heatmap and 30-day forecast.
