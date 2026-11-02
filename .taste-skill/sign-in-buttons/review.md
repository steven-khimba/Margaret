# Welcome sign-in buttons

Focused update within Margaret's existing native system. No direction draw or seed: the user asked to preserve the sparse composition and make sign-in choices obvious. The supplied before photo is in `before/user-photo.jpg`; the final dark portrait is `preview.png`.

The wordmark and open space remain. Every option now says “Continue with…” and has a full-width button shape. Apple uses the primary inverted fill, while Google, Microsoft and email use the shared outlined variant. All styling stays in `MargaretButtonStyle` and `MargaretTheme`; existing secondary actions retain their previous treatment. Buttons keep a 54-point minimum, grow with Dynamic Type and have 12-point gaps.

ROUND 1
Seen in one second: Margaret and a visible Apple button, with three outlined alternatives.
Idea (one sentence): Keep the quiet welcome while making every sign-in method visibly actionable.
Live thing: Provider actions and the separate email/code flow.
Layout words by section: welcome=wordmark / actions=vertical stack.
Scores: design 7 · usability 7 · creativity 6 · content 8 → overall 6.9
Caps applied: Native app review; marketing-page imagery and motion caps do not apply.
Top three problems (most visible first), each with the screenshot it shows in and the fix:
1. `dark/89ACAACD-C17E-4AB0-8F7E-6124A18769DD.png`: portrait spacer minimums push email below the landscape viewport. Remove the extra spacers and reduce stack spacing on short screens.
2. No additional visible issue requiring a change within the requested scope.
3. No additional visible issue requiring a change within the requested scope.

ROUND 2
Seen in one second: Margaret and four clearly defined sign-in choices.
Idea (one sentence): Keep the quiet welcome while making every sign-in method visibly actionable.
Live thing: Email sign-in, draft preservation when returning with Back, and existing provider actions.
Layout words by section: welcome=wordmark / actions=vertical stack.
Scores: design 8 · usability 8 · creativity 6 · content 8 → overall 7.6
Caps applied: Native app review; marketing-page imagery and motion caps do not apply. Creativity remains conventional by design.
Top three problems (most visible first), each with the screenshot it shows in and the fix:
1. Maximum accessibility text requires vertical scrolling (`light/review-2.jpg`, `dark-large/review.jpg`). Keep the scrollable layout and fully wrapping labels; UI journeys confirm email remains reachable.
2. External provider authentication remains unverified against live accounts; this update changes presentation only.
3. No remaining visible issue requiring a change within the requested scope.

## Evidence

- Final `npm run check`: 79 tests, 65 guard assertions, lint, formatting, boundaries, types, contracts, builds and public-artifact checks passed. SwiftLint and `git diff --check` also passed. Existing formatting failures in API, browser and test files were corrected with Prettier only.
- Browser: seven local fixture journeys passed with `npm run test:e2e`.
- Simulator: 13 native unit tests and three native UI journeys passed on iPhone 17e in light mode, including normal and maximum accessibility text, email/code, return navigation, job/note recovery and sign-out. Screenshots exported to `light/`; changed welcome/email/code captures reviewed in `light/review-1.jpg` through `review-3.jpg`.
- Simulator: portrait/landscape welcome and email navigation passed on iPhone 18 Pro Max in dark mode at normal and maximum accessibility text. Final captures are in `dark-final/` and `dark-large/`. Normal landscape now shows all four options; maximum text scrolls.
- Busy/disabled and error states were reviewed in light and dark (`states/`). These are actual simulator screenshots from a temporary preview host compiling the repository's unchanged view sources with injected session states. They establish rendering, not a provider/network outcome. No preview hooks were added to the shipping app; the temporary host was removed from the simulator.
- No new imagery, fonts, dependencies, sample marketing content or provider configuration. Test email addresses in screenshots are synthetic fixtures. Browser DOM inspection does not support SwiftUI and is not claimed.
- No deployment, TestFlight upload or live provider/workspace verification was performed.
