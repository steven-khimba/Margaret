# Call photos, files and estimate attachments

The call screen now offers **Photos and files**. The caller selects a real job, chooses **Job note**, **Part of the next estimate**, or an existing draft estimate, then presses **Save and discuss**. A confirmed job note is saved before content reading begins. Existing approved documents are never edited by this flow.

## Behaviour

- Show the five newest accessible photos after the caller grants access. Limited photo access is respected; Choose photos works without granting broad library access. Camera and the system Files picker are also available. Files uses the system's Recents and providers rather than scanning private device storage.
- Accept up to five attachments and 5 MiB in total. Photos are normalized to small JPEGs with metadata removed. The selected bytes, optional note and exact job/customer/context are frozen once a save starts.
- Estimate photos are included in the PDF. All originals remain on the job note; supporting files are bound by ID and hash into the estimate snapshot and downloadable privately from its review screen. An exported PDF lists supporting filenames; it does not bundle arbitrary file bytes.
- A next-estimate selection is queued for the next estimate in this call on the exact selected job. It is consumed once a matching draft save is confirmed. Quotes and invoices do not consume that queue. Hanging up discards an unconsumed queue; the saved job note remains.
- Existing estimates use version/hash checks and a stable operation across retries. If an estimate update is unconfirmed, the panel says the job note is saved and offers a safe retry or discussion of the saved note alone.
- The caller can close the panel while saving, keep talking and end the call immediately. Competing mutation tools receive a temporary busy result. Late analysis cannot reach an ended call. Attach more files starts a new batch after a confirmed note save.

## Content reading

The API reads private stored bytes, never a model-supplied URL. A bounded Responses request produces a short description, then the app supplies that description to the ongoing call as untrusted user data. It has no mutation tools or commercial approval authority.

Images up to 1 MiB, the first eight pages of each readable PDF, the first 32,000 characters of text, and supported Office/RTF files up to 512,000 bytes can be read. Original saved files remain unchanged. Unsupported, encrypted or oversized content is saved but may be unreadable; Margaret receives an explicit unavailable/pending result when the reading cannot be confirmed. PDF page limits accompany the result. Reading requires a configured provider key and uses the business AI-task allowance.

Provider operations are reserved before the request and replay cached outcomes. Unknown provider outcomes are not automatically repeated. Retrying a confirmed unavailable reading is an explicit new analysis operation. No attachment contents are written to routine logs.

## Local verification

- `npm run verify`: passed locally with Node 24.16.0 and isolated browser ports 18871/18872. Includes `npm run check`, 258 tests in 63 files, 71 guard assertions, 17 browser journeys, zero audit vulnerabilities and a Worker dry run. No deployment occurred.
- `npm run lint:ios`: passed, including SwiftLint and native source policy.
- Eight attachment tests passed: lost upload reply, unreadable contents/new batch, late reading after hangup, five-file limit/exact queue, stale customer rejection, immediate hangup during upload, next-estimate consumption, and exact existing-estimate retry preserving original content.
- Forty-six existing native voice/document/transport tests passed in the simulator.
- Eleven visual/PhotoKit test methods passed across separate simulator runs: four call variants, four document variants, the permission matrix, actual five-most-recent-photo fetching and the nested estimate attachment sheet. Reviewed light/dark and maximum accessibility text, selected/empty states, focused note input, loading, error and disabled controls. The simulator used a hardware keyboard; physical software-keyboard behaviour still needs device acceptance.
- Native simulator: iPhone 18 Pro / QA simulator `9CB8E5FC-0D18-4C4D-A138-73FB3F51347A`. Signed Debug build and all provider responses in these tests were local fixtures. Real PhotoKit used seven synthetic images and returned five in descending creation order.
- API tests cover atomic/replayed attachment notes, route-specific body limits, mocked-provider PDF bounds/deduplication, stale context rejection, tenant isolation in private Cloudflare storage, exact supporting-file snapshots and private downloads.
- Generated a two-page estimate through the local API with synthetic photo/text fixtures. Rendered and reviewed both PDF pages.

An early combined visual run was terminated by the simulator. Separate final visual runs passed. A later retry test initially used mismatched fixture job IDs; the client correctly rejected that response, and the fixture was corrected. No production safety check was relaxed.

## Review

Reviewed the scoped patch for tenant/context binding, content hashes, immutable commercial snapshots, retry identity, provider outcomes, call lifecycle, untrusted content and native text propagation. Fixed a stale PDF-view refresh, preserved supporting files when editing documents, kept End call reachable during upload, and replaced a clipped destination picker label with wrapping text. No further actionable findings remain in this scoped review.

This is source implementation and local verification only. No Worker release, archive, TestFlight build, physical camera/file-provider acceptance or real live-call content handoff was performed.

## Evidence

- [Final destination control and estimate sheet](../../artifacts/reviews/call-attachments-2026-11-03/final-wrap-estimate-sheet.jpg)
- [Final call states](../../artifacts/reviews/call-attachments-2026-11-03/final-wrap-call.jpg)
- [Light call review](../../artifacts/reviews/call-attachments-2026-11-03/final-light-call.jpg)
- [Dark call review](../../artifacts/reviews/call-attachments-2026-11-03/final-dark-call.jpg)
- [Accessibility call review](../../artifacts/reviews/call-attachments-2026-11-03/final-large-call.jpg)
- [Document editor and supporting files](../../artifacts/reviews/call-attachments-2026-11-03/final-light-document.jpg)
- [Accessibility documents](../../artifacts/reviews/call-attachments-2026-11-03/final-large-document.jpg)
- [Permission states](../../artifacts/reviews/call-attachments-2026-11-03/final-permissions.jpg)
- [Rendered PDF page one](../../artifacts/reviews/call-attachments-2026-11-03/estimate-attachments.png) and [page two](../../artifacts/reviews/call-attachments-2026-11-03/estimate-attachments-page-2.png)
- [Synthetic estimate PDF](../../artifacts/reviews/call-attachments-2026-11-03/estimate-attachments.pdf)
