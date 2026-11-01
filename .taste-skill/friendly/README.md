# Friendly iOS flow — 1 November 2026

Retains the existing Ionic-inspired native surfaces, green accent and adaptive system typography. The change expresses warmth through remembered work, clearer wording and recoverable actions. It adds no simulated activity, personality monologues or unconnected features.

The home screen now offers one reachable primary action and a real recently opened job. Saving a job opens it directly. Enquiry and note drafts survive relaunch within the same service, user and business. Save errors preserve writing, Clear draft offers Undo, and successful saves have concise feedback and native haptics. Account details and pilot limitations live in Your account.

## Verified

- `npm run check`: passed, including 63 tests, guard fixtures, lint, types, contracts and production artifacts.
- Five Playwright journeys passed using the isolated test mailbox and business database.
- Eight focused native unit tests and two native UI journeys passed on iPhone 18 Pro Max / iOS 27.0. Report: `/tmp/margaret-friendly-verified.xcresult`.
- The large-text journey passed again after correcting prompt contrast: `/tmp/margaret-friendly-contrast-verified.xcresult`. This rerun executed one test; the earlier incorrectly filtered zero-test run is not counted as evidence.
- Real dark appearance was selected with `simctl ui`, with the largest accessibility text category supplied to the app. Light appearance was restored afterward. Earlier light-mode workflow screenshots were also reviewed.
- Zero moderate-or-higher audit findings; Worker dry run passed with the provisioned authentication binding.

The screenshots contain synthetic test data. `large-text-form-dark.png` shows the corrected address wrapping and explicit adaptive prompt colour; a relative secondary style was too faint in a text-field prompt. `large-text-home-dark.png` shows that the main action remains reachable. `saved-note-dark.png` and `resume-job-dark.png` show actual responses from the local test backend.

These are simulator and mocked-provider results. Haptic feel, real email/social-provider acceptance and physical-device behaviour remain unverified. The legacy file-protection test limitation is separate from these focused tests. Live Cloudflare provisioning and release blockers are recorded in `docs/cloudflare-setup.md` and `docs/ios-testflight.md`; no TestFlight upload is claimed.
