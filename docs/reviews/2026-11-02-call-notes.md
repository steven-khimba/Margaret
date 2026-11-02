# Notes from calls — local implementation review

Margaret can prepare an added note, a complete replacement of an existing note, or an archive request during a native call. The caller reviews the exact job and note before pressing Save note or Archive note. Archiving keeps the body and original date, removing it from active notebook and future assistant context. The notebook reloads after the call closes.

The server resolves job access, binds each change to customer and context version, and checks the original note version. Record, audit, learning-source withdrawal and exact-content retry receipt commit together. Lost replies retain the same request. Automatically learned memories supported by changed source text move into review; independently confirmed owner instructions stay confirmed. Older native clients do not receive the new tool. Existing private SQLite workspaces receive additive note columns without losing data. The current PostgreSQL fixture schema includes them; existing development databases require equivalent additive columns.

The implementation preserves the other changes already present in the shared checkout. Shared guard runs temporarily create intentionally invalid files, so the final complete JavaScript/TypeScript gate ran in `/tmp/margaret-call-notes-verify`, with separate browser ports 8896/5296.

- `npm run check`: passed; 224 tests across 51 files, 65 positive/negative guard assertions, lint, formatting, architecture, contracts, types, builds and public-artifact checks.
- `npm run test:e2e`: 15 passed, including authenticated add/update/archive and notebook visibility.
- Local iOS build-for-testing: passed using Swift 6 and warnings as errors.
- Local native regression suite: 18 passed; note wire parsing, explicit selection/confirmation, retry payload preservation, unknown outcomes, call routing, cleanup and existing job behaviour.
- Local note visual suite: 3 passed. Actual simulator sheets were inspected in light/dark, largest accessibility text, keyboard, job/note selection, disabled save and uncertain-save states. The learning toggle stacks its label above the switch at accessibility sizes. Error feedback scrolls into view at large sizes and sits beside the action at normal sizes.
- `swiftlint lint --strict --quiet`: passed with no violations. Final architecture and incremental local native build also passed after adding the notebook refresh.

The existing Margaret components and theme provide the visual direction. No new palette, typography or decorative system was introduced. The sheet answers “Which job and note will this change?” before the action. The fixture customer, job and writing shown in screenshots are test data. SwiftUI does not expose a browser DOM; no browser design-inspector pass is claimed for these screens.

Screenshots and source fingerprints: [local verification receipt](../../artifacts/reviews/call-notes-2026-11-02/verification.json). Native result bundles remain under `/tmp/margaret-call-notes-*.xcresult`.

No production deployment, real-provider call, physical-device check or TestFlight release was performed for this change.
