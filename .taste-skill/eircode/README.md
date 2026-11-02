# Eircode and job address verification

Implementation: Margaret asks for the customer's Eircode when preparing a job, attempts a read-only lookup on the iPhone, confirms a matching full address, and includes it in the review before Save job. Lookup failures prompt for manual address entry. Neither names nor postcodes resolve customer identity. Calls retain their original customer context.

The native job form and Job address sheet include Eircode lookup, an editable full address and Open in Maps. The link requests driving directions from the person's current location; Margaret does not request location permission. Address edits apply to the selected job, not other jobs or the customer's default address.

Lookup results must contain the exact normalized code and Irish region, offer multiple address components, and be unambiguous. Apple coverage is best effort, not the licensed Eircode address database. SDK requests are cancelled on screen/call exit or after 20 seconds. Manual edits or customer selection cancel pending form results. Voice results are correlated by tool call ID and contain no shared customer cache, with six lookup attempts per call. Old app versions receive no lookup tool. Their existing single prepare_job flow remains supported.

Saved edits require office membership and the selected business, job ID, customer ID, context generation and job version. Stale or relinked requests are rejected. An uncertain save asks the owner to reload before retrying. Only the confirmed server record updates the local job list, and a late response cannot replace a newly linked customer.

Evidence boundaries:

- Repository: `npm run check`, `npm run lint:native`, and `git diff --check`.
- Local browser / mocked services: 10 Playwright journeys, including quote approval, retry and same-name customer isolation.
- Local API: PostgreSQL fixture and Cloudflare Durable Object SQLite tests cover tenant/role denial, current version updates, stale versions and changed customer context.
- Simulator: iPhone 18 Pro Max, iOS 27. Unit tests cover parsing, URL encoding, strict address result selection, cancellation, per-call result ownership, call end and lookup limits. Native UI exercises invalid-code fallback, manual save/reopen and the destination inside Maps with driving directions selected. The simulator has no current location, so an active navigation session is not claimed. Screenshot gallery includes light, dark, accessibility text, disabled/busy/error/success, keyboard and actual address sheet states.
- Live provider smoke: Apple MapKit on macOS returned `Leinster House / Kildare Street / Dublin 2 / D02 XR20 / Ireland`, country IE, for the public venue Eircode D02 XR20. No customer address was used. This is provider evidence on macOS, not a physical iPhone or live voice conversation.
- These changes are local. No Worker deployment or TestFlight upload is part of this task.

References: [Apple geocoding](https://developer.apple.com/documentation/mapkit/mkgeocodingrequest), [Apple Maps URLs](https://developer.apple.com/documentation/mapkit/unified-map-urls), [OpenAI live delegation](https://developers.openai.com/api/docs/guides/live-delegation), [public venue address](https://data.oireachtas.ie/ie/oireachtas/corporate/other/2024/2024-01-17_guide-for-attending-leinster-house_en.pdf).

Release the API before the new iOS build: the app advertises `addressLookup`, which older API versions do not accept. The updated API continues to support old clients without the lookup capability.
