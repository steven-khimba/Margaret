# Shared sign-in label

Focused copy/layout revision within the existing native design; no new direction or seed. Before: `../sign-in-buttons/preview.png`. After: `preview.png`.

“Continue with:” appears once above buttons labelled Apple, Google, Microsoft and Email. VoiceOver button names retain the complete “Continue with…” context. Existing button treatment, margins, actions and email navigation remain.

ROUND 1
Seen in one second: Margaret, a shared sign-in instruction, and four clear choices.
Idea (one sentence): Say the instruction once and let each button name its option.
Live thing: Existing provider actions and the separate email sign-in flow.
Layout words by section: welcome=wordmark / sign-in=label and vertical button stack.
Scores: design 8 · usability 8 · creativity 6 · content 8 → overall 7.6
Caps applied: Native app review; marketing imagery/motion caps do not apply. Conventional controls are deliberate.
Top three problems (most visible first), each with the screenshot it shows in and the fix:
1. Maximum text in landscape requires scrolling (`large-review.jpg`); preserve readable text and working scrolling. Both simulator journeys reached email and returned successfully.
2. No other visible issue requiring a change within this copy revision.
3. Live provider sign-in remains outside the evidence established by these layout checks.

## Verification

- `npm run check` passed: 79 tests, 65 guard assertions, lint, formatting, architecture, types, contracts, builds and artifact checks. SwiftLint and `git diff --check` passed.
- `npm run test:e2e`: seven local fixture journeys passed.
- Four focused simulator journeys passed: iPhone 17e light and iPhone 18 Pro Max dark, each at standard and maximum accessibility text. Reviewed all exported welcome and email screenshots, including portrait, landscape and disabled email action. Normal landscape keeps all four choices visible.
- Busy/disabled and error rendering captured separately in `states/`, using a temporary simulator preview host compiled from the same repository sources with injected session states. These are rendering checks, not provider/network verification. The host was removed after capture; no preview code was added to the shipping app.
- No additional imagery, fonts, dependencies, provider configuration or sample content. Browser DOM inspection does not apply to SwiftUI. No TestFlight upload or deployment.
