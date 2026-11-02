# Gmail connections review

The home gear opens Settings → Connections. Owners can connect or reconnect Gmail through Google's system-browser consent, view the stored mailbox address, and confirm disconnect. The screen distinguishes unavailable configuration, failed reads and uncertain mutations. Gmail reading and selected-enquiry import remain in the web workspace.

## Design decisions

The dealt direction is **Framed sheet**, seed **460883436**, adapted to its phone layout with Margaret's existing theme, typography, margins and components. No redraw. The desktop frame disappears on the phone; native page and sheet presentation remain. The product's face comes from the actual business and connected mailbox. The access explanation and explicit confirmation supply the product-specific content; no imagery or invented usage numbers were added.

- Settings answers which account and business are active, and where connections are managed.
- Connections answers which mailbox Margaret can read and what access is permitted.
- Disconnect names the business and mailbox, explains retained enquiries, and keeps both choices at the bottom.

All screen content is flat and aligned to the shared margins. Green is reserved for confirmed connected status; navigation is neutral. There is one primary action per screen. Long addresses and titles wrap at maximum Dynamic Type, with scrollable content above fixed actions. The new screens introduce no keyboard fields; Google's account-entry UI remains external.

The first screenshot pass exposed a cramped system confirmation and an error too far down the page. A native Margaret sheet replaced the confirmation, and errors moved beside connection status. The maximum-text UI journey then exposed a cancel action below the visible content; both confirmation choices now remain at the bottom.

The browser DOM inspector does not support SwiftUI, so no browser-inspection pass is claimed for native screens. Native source guards, SwiftLint, actual simulator captures and UI journeys provide the evidence. Fixture names and addresses (`Garden care`, `Kearney Painting`, `garden@example.test`, and generated `native-*` addresses) are test data, never production defaults.

## Verification boundaries

The API tests cover the one-use browser launch, cookie and PKCE binding, native callback, denied consent, owner access, expiry, cancellation, callback replay, provider failures, and tenant isolation. The complete native OAuth flow also runs under PostgreSQL's restricted `margaret_runtime` role, including the column-specific browser-launch update grant. The Cloudflare runtime test upgrades an existing SQLite workspace without dropping stored records. Native model tests verify server-confirmed status, rejected callbacks, cancellation, uncertain disconnect and account/business changes during requests.

The main repository check and browser journeys have passed. The initial isolated run was needed because concurrent guard runs in the shared checkout produced conflicting temporary probes; the full check subsequently passed in the main checkout too.

Final verification on 2 November 2026:

- `npm run check`: passed, including 170 tests and 65 guard assertions. Receipt: `/tmp/margaret-connections-approved-check.log`.
- `npm run test:e2e`: all 11 browser journeys passed after the final repository check. Receipt: `/tmp/margaret-connections-approved-e2e.log`.
- Native: 15 distinct targeted tests passed across the model, authentication, visual and UI suites. Results: `apps/ios/.build/connections-final.xcresult` (13), `connections-reviewed-light.xcresult` (visual rerun and regular disconnect journey), and `connections-accessibility-confirmed.xcresult` (dark maximum-text disconnect journey).
- Visual review: 64 state captures across light/dark and regular/accessibility text, plus actual navigation and confirmation journeys. The final confirmation keeps both actions visible at maximum text size. Native UI test scrolling is scoped to the Connections page, accounts for the fixed footer and stops when confirmation appears.
- Selected screenshots: [Settings](final/Settings-connections-entry.png), [regular confirmation](reviewed-light/Actual-disconnect-sheet-light.png), [maximum-text confirmation](reviewed-dark/Actual-disconnect-sheet-dark-large.png), [disconnected status](reviewed-dark/Disconnected-mailbox-dark-large.png).

No production Worker or TestFlight build was published. Google responses were mocked, and native UI journeys used an isolated local fixture. Live Google consent, physical-device operation and release acceptance remain unverified. Existing local PostgreSQL databases need the two additions documented in `docs/google-setup.md`; private SQLite workspaces apply them automatically.
