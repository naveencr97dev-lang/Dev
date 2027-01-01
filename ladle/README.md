# Ladle

A recipe keeper, meal planner and grocery list for iPhone. Everything is included: no account, ads, tracking or paid tier.

- **Add** from a link, a caption, a photo of a page, or by hand. `Sources/Core/Importer.swift` reads the recipe data most sites publish, then plain text. What the rules can't sort goes to Apple's on-device model (iOS 26 with Apple Intelligence), and anything it returns that isn't in the source is dropped.
- **Cook** one step at a time, with the ingredients of that step, timers, and the screen kept on.
- **Scale and convert**: every amount in a line changes, into amounts a measuring set can do.
- **Plan** a week, copy the last one, and send it to one grocery list that joins equal things and sorts them by aisle.
- **At home**: saved recipes that use what you have, fewest missing things first.
- **Nutrition**: the site's figures, or an estimate that shows its working and what it left out.
- **Nothing gets lost**: the previous save, daily copies for seven days, and a ZIP backup that also holds a printable cookbook.

## Layout

- `Sources/Core`: the engine, Foundation only. `cd ladle && swift test` runs its tests on any computer.
- `Sources/App`: the SwiftUI app.
- `Tests/UITests`: walks through the app's main tasks and takes the screenshots.
- `LADLE_PAGES=/folder swift test --filter PagesProbe` prints what Ladle makes of saved web pages.

## Build

GitHub's "Ladle" workflow or Codemagic's "Ladle unsigned IPA" makes an unsigned IPA. Sign it before installing.

## Limits

- Videos aren't listened to. A caption, a link in it, or a screenshot is needed.
- Instagram often shows pages only to people who are signed in. Ladle then opens the page in its own browser view.
- The Share menu button (`Sources/Share`) opens Ladle in a way iOS tolerates but does not promise. If it fails, the link waits on the clipboard and Ladle offers it.
- Recipes stay on one phone. Moving to another needs a backup, or the iPhone's own backup.
