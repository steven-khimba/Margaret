# Welcome sign-in links — build 5

The user specified the composition: only Margaret, no tagline, and four sign-in links. This is a focused revision within the existing native design system; no new visual direction was drawn.

Before: the wordmark, two lines of introductory copy, Get started, then an email-first sheet with providers behind a disclosure.
After: the wordmark and plain Apple, Google, Microsoft and Email links. Email opens a separate full screen, with the shared Back header, labelled fields and keyboard Done control. Provider links call the existing external authentication flow directly. No provider configuration is implied by this change.

Keep: adaptive typography and colours, 24-point margins, 54-point minimum link targets, email draft preservation, code verification and sign-out behavior. The screen should stay readable in landscape and at accessibility text sizes.

## Verification

Reviewed the changed welcome, email and code screens in light mode at normal and maximum accessibility text, plus dark portrait/landscape. Links have 54-point minimum targets; landscape remains scrollable. Email/code fields and disabled actions retain the shared native styling. The separate email screen preserves its entry when returning with Back.

All 12 native unit tests and four native UI journeys passed on iPhone 17e; the dark portrait/landscape journey also passed on iPhone 18 Pro Max. `npm run check` passed 77 tests and 65 guard assertions, five browser journeys passed, SwiftLint passed, audit found zero vulnerabilities and the Worker dry run passed. Earlier check attempts encountered two test timeouts during archive compilation and a temporary guard-fixture file disappearing during formatting; the isolated final repository check passed unchanged.

External provider screens remain provider-owned and live provider sign-in is unverified. This update changes entry/navigation, not provider configuration. No browser DOM inspector result is claimed for SwiftUI.
