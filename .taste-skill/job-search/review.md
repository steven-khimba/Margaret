# Job search component review

The contractor needs to find an existing job by the details they remember: work, customer or address. A labelled search field sits immediately above each job list, with one neutral search icon, a stable clear target and plain results. It preserves the Jobs actions and existing surfaces. No new style direction, colour, panel system or typeface is introduced.

Review active/archived lists in both appearances and regular/maximum accessibility text, including matching, no results, empty, loading and error states. Actual UI journeys must cover keyboard input/dismissal, clearing, retained search after opening a job, Eircode matching and archive/restore navigation. Browser DOM inspection is inapplicable to native SwiftUI.

Final review: all 108 state captures and 38 interaction captures inspected. Search labels and text scale, icons remain inside their field, the short accessibility prompt is readable, and the clear control has a verified 44-point target in both journeys. Keyboard Search and Done dismiss typing, and Call Margaret returns. No visual blocker found in this component change. Existing error and scroll behavior is retained.
