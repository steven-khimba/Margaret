# Job notebook implementation

The user selected Notebook and requested removal of the Enquiry tag. The native job page now puts the title, customer link, an outlined Call Margaret action and saved notes above a fixed Add note action. There is no status tag or inline empty note form on this page. Continue note reopens unfinished writing in the editor sheet.

Style: true-black-flat, seed 977201031, with the existing MargaretTheme palette, system typography and MargaretComponents. No style redraws. The footer uses the shorter “Notes stay with this job” so the customer's name does not inflate the fixed action area at maximum text size.

The screen answers “What do I need to know about this customer's job?” The editor answers “What should I record here?” Both derive their scope from the same job/customer binding. Example screenshots use invented fixtures (Patio repair for Niamh Byrne; Hall and stairs for Aoife Murphy).

The editor keeps clear/undo, failed-save recovery and draft isolation. Its positive learning preference lives in Note options, maps to the existing exclusion flag, and is retained when closing and reopening this job's editor. Business learning policy is unchanged. Failed saves scroll their feedback and Check saved notes action into view.

Screenshot review covers light/dark, regular/maximum accessibility text, empty/populated/error notebook reads, empty/draft/stale editor sheets, customer-link sheets, keyboards, disabled Save, learning exclusion, failed saves, and pending saves across navigation. Large content remains scrollable; a fixed bottom action does not cover the last rows. The two initial large-text option checks exposed test taps behind the fixed footer; the test now scrolls the expanded options into view and targets the visible switch. No tests were skipped or suppressed.

These are actual simulator renders and UI test captures. Browser DOM inspection does not support SwiftUI, so no browser inspector result is claimed. Verification is local with mocked server/provider boundaries; physical iPhone acceptance and a new TestFlight distribution are separate.

See verification.json for result bundles, checks and source hashes. The screenshot files are named by state, theme and text size; only fixture data is present.
