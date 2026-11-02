# Margaret native welcome

## Direction

Editorial greeting, seed 1318796537. No redraws. The app-screen run applies; the desktop dashboard grid is adapted to a native authentication screen with no workspace data or navigation yet. The existing adaptive neutral palette and system type are retained, with the system serif reserved for Margaret’s name. Native navigation keeps its OS-provided material, consistent with the existing app design.

## Inventory and intent

- Margaret is a familiar admin partner, not a corporate dashboard.
- The current pilot holds jobs and notes.
- This screen precedes business membership and has no customer data.
- The immediate job is signing in on an iPhone.
- Apple, Google, Microsoft and email-code flows already exist.
- Code entry has a five-minute window and supports iOS autofill.
- Authentication can be busy, fail, or need a different email.
- Dark mode, large text, smaller phones and landscape must remain usable.
- The source screenshot is a native Form with three large grouped panels.
- No new provider capability, voice, billing or sync is implied.

Question: How do I get into Margaret?

Idea: Margaret’s promise of less admin becomes a welcome that asks for one decision at a time.

Signature: the typeset Margaret name above a quiet, unboxed welcome; the sign-in sheet brings forward the next decision and collapses to the email-code task when a code has been sent.

Copy is retained: “Margaret.”, “A little less admin.”, “Your jobs and notes, together.” All existing providers remain available. No sample claims or invented product data. No photographs or illustration assets.

## Visual critique

Before: three competing rounded groups, equal emphasis on every provider, inactive email action occupying the first screen. After: one inverted primary action, secondary options on demand, and a centred welcome. Same 28pt margins; a 420pt maximum column prevents very wide controls on larger displays.

Round 1: the welcome hierarchy is clear in dark mode. The email placeholder was too faint, and its accessible name followed the placeholder. Both corrected. The sheet keeps an explicit Close action and preserves typed values when dismissed.

Native verification replaces browser inspection: the skill's browser inspector requires a DOM, and its source linter explicitly rejects Swift files. No browser-inspector pass is claimed for this native screen. SwiftLint, Xcode builds, XCUITest screenshots and simulator reviews are the relevant gates.

The seven app-screen critique questions: the primary action answers the screen's question; edges align; neutral controls leave only native navigation tint; no numerical claims or duplicated values; no zero/missing data states; no charts or legends; native sheet navigation adapts and scrolls at large text and in landscape. Full layout review and test results are recorded after the final run.

Round 2: strengthened the welcome subline and both field prompts using adaptive label ink at 70% opacity (roughly #4d4d4d on white and #b3b3b3 on black). The smaller 390pt phone retains the same two-action hierarchy. Maximum accessibility type wraps and scrolls rather than shrinking. Native app-cropped landscape test attachments proved unreliable, so the capture helper now records the full device screen.

## Final review

The final 390pt light portrait, 440pt dark portrait, 956pt landscape welcome and sign-in sheet were opened and reviewed. All controls retain their hierarchy and alignment. Maximum accessibility text is deliberately scrollable. Full-screen landscape captures confirm that the earlier clipping belonged to XCTest’s app screenshot crop, not the rendered interface. The final screen trades immediate visibility of every provider for a quieter first decision; other providers take one extra tap. The only remaining material is the existing native toolbar treatment.

Validation: npm check passed (68 tests, 46 guards), five browser journeys passed, SwiftLint passed, signed native build passed, three native journeys passed. The focused layout test passed again after the contrast and screenshot-helper adjustments. Test email addresses and job records appear only in local test captures. No live sign-in or TestFlight publication is claimed. See docs/app-styling.md for report paths.
