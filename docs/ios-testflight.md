# iOS TestFlight release

Build policy: **All checks, builds, simulator tests, archives and signing run locally only.** GitHub is for Git hosting; do not use GitHub Actions or Xcode Cloud. Release receipts retain local verification and signing evidence.

Current TestFlight release: **0.1.0 (35)**. Bundle **ie.margaret.app**, Apple team **Q7B779J9VA**.

On 1 November 2026, builds **2, 3, 4 and 5** were expired at the user’s request. Build 6 was the only verified active TestFlight build before this upload; it has not been expired by the build 7 release. Apple retains expired build records. Evidence: `artifacts/releases/testflight-older-builds-expired.jpg`; receipt: `artifacts/releases/testflight-older-builds-expired.json`.

## Build 35 — distributed to Margaret Internal

App Store Connect shows **0.1.0 (35)** as **Testing** for the existing tester in **Margaret Internal**. English (U.K.) testing notes are saved. The build carries explicit VAT requests into draft preparation, verifies layout persistence, handles reciprocal spoken farewells and starts media negotiation earlier. The production synthetic call received greeting audio and exercised the native farewell matcher when the provider omitted the end-call tool. Physical-iPhone greeting latency remains unmeasured. [Release receipt](../artifacts/releases/testflight-build-35.json) · [What to Test](release-notes/0.1.0-35.md).

## Build 34 — distributed to Margaret Internal

App Store Connect shows **0.1.0 (34)** as **Testing** for the existing tester in **Margaret Internal**. English (U.K.) testing notes are saved. This build includes in-call estimate corrections, fixed-price and per-unit clarification, draft recovery, Eircode read-back improvements and the three-second Done countdown. The matching voice backend is live. [Release receipt](../artifacts/releases/testflight-build-34.json) · [What to Test](release-notes/0.1.0-34.md).

## Build 33 — distributed to Margaret Internal

Apple accepted **0.1.0 (33)** at **17:33 UTC on 3 November 2026**. Do not upload it again. App Store Connect shows **Testing** for the one tester in **Margaret Internal**, with the English (U.K.) testing notes saved. [Review and local verification](reviews/2026-11-03-spoken-pdf-review.md) · [Release receipt](../artifacts/releases/testflight-build-33.json) · [What to Test](release-notes/0.1.0-33.md).

## Build 32 — distributed to Margaret Internal

Build **0.1.0 (32)** includes the committed voice continuity, upcoming/historical job access, in-call photos/files, job-note/estimate attachments and Home menu changes. Existing live Astra delegation is preserved; the separate offline feature is excluded. [What to Test](release-notes/0.1.0-32.md); [review](reviews/2026-11-03-build-32.md).

Local checks passed 259 repository tests, 71 guards, 17 browser journeys, native lint, zero audit vulnerabilities and Worker dry run. A fresh signed simulator run passed 213 native tests with one physical-device protection skip. The local archive passed signature, bundle/version, production service URL, photo-permission, privacy/assets and Debug override checks. Worker 7f496728-8190-4e4c-b135-5728e79ba0b0 is live. Apple accepted the upload at 17:11:38 UTC on 3 November 2026. App Store Connect shows build 32 as Testing for Margaret Internal (one tester), with English (U.K.) testing notes saved. [Release receipt](../artifacts/releases/testflight-build-32.json).

## Build 31 — distributed to Margaret Internal

Build **0.1.0 (31)** includes job search and both archive menus. The user explicitly resumed release after those changes were merged. [What to Test](release-notes/0.1.0-31.md); [review](reviews/2026-11-03-build-31.md).

[PR #9](https://github.com/steven-khimba/Margaret/pull/9), source **b433120**, merged as **07441e3** with an identical tree after source and PR GitHub web/API/browser gates passed. Fresh release checks passed 241 repository tests, 65 guards, 17 browser journeys, native lint, zero audit vulnerabilities and Worker dry run. Native Sources, Tests and UITests exactly match verified source **a62af59**: 13 focused model/visual tests, two complete simulator journeys, 108 reviewed state captures and 38 interaction captures. Every iOS build, test, archive and signing step ran locally. No backend deployment was needed; the API, web, domain and database match the deployed build 28 source. Live TLS, health, private API denial and public-site smoke passed.

The freshly signed archive matches its **642-file** source manifest. Signature, version, Apple entitlement, privacy/assets, production URL and debug-override exclusion passed. Apple accepted build 31 at **13:31:04 UTC on 3 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 31 again.** The known WebRTC dSYM warning limits framework crash symbolication. Build 30’s older archive remains unuploaded.

During build 32 release preparation, App Store Connect was rechecked and showed **Build 31 — Testing — Margaret Internal**. The earlier authentication block is resolved, and build 31 was available before build 32 was distributed. Physical-device installation and acceptance are unverified. [Release receipt](../artifacts/releases/testflight-build-31.json); [live receipt](../artifacts/releases/build-31-live-health.json).

## Job search — included in the build 31 upload

Active and archived jobs can be searched by title, customer or address, including Eircodes. Local verification passed 241 repository tests, 65 guards, 17 browser journeys, native lint and 15 focused native tests/journeys; reviewed 108 state captures and 38 interaction captures. Audit found zero vulnerabilities and Worker dry run passed. [Review](reviews/2026-11-03-job-search.md). This later source change is not included in the existing build 30 archive. A new matching local archive is required before a future upload. This work was held before upload at the user’s request. The user resumed release, and a fresh matching build 31 archive has now been uploaded. [PR #8](https://github.com/steven-khimba/Margaret/pull/8), source **a62af59**, merged as **16ede27** with an identical tree after source and PR GitHub web/API/browser gates passed.

## Build 30 — local archive; release held

Build **0.1.0 (30)** moves Archived jobs into the Home **Jobs options** three-dot menu. Add a job remains visible and Settings keeps its gear; crew visibility is unchanged. It also includes build 29’s individual Job options menu. [Review](reviews/2026-11-03-archived-jobs-menu.md); [What to Test](release-notes/0.1.0-30.md).

Local verification passed 241 repository tests, 65 guards, 17 browser journeys, native lint, seven native model/visual tests and two complete archive/cancel/restore UI journeys. Reviewed 36 state captures and 48 journey captures. Audit found zero vulnerabilities; Worker dry run and live TLS/health/private-route denial/public-site smoke passed. No backend deployment is needed.

[PR #7](https://github.com/steven-khimba/Margaret/pull/7), source **1141288**, merged as **f2827b1** with an identical tree after both source and PR GitHub web/API/browser gates passed. The locally signed archive matches its 635-file source manifest. Signature, version, Apple entitlement, privacy/assets, production URL and debug-override exclusion passed. **The user requested holding release for remaining changes before upload. Build 30 has not been exported or uploaded.** No processing, saved beta notes or internal assignment is claimed. The Codex browser loads Apple’s sign-in form and requires authentication. Build 28 remains the current verified release. [Release receipt](../artifacts/releases/testflight-build-30.json).

## Build 29 — uploaded; internal distribution awaits Apple sign-in

Build **0.1.0 (29)** moves Archive job into the active notebook header's three-dot **Job options** menu and removes the large inline button. Confirmation, cancel, safe retry and Restore job remain. Add note stays primary and editing/navigation disable during archive requests. [Review](reviews/2026-11-03-archive-menu.md); [What to Test](release-notes/0.1.0-29.md).

[PR #6](https://github.com/steven-khimba/Margaret/pull/6), source **747a371**, merged as **8ffd296** with an identical tree. Both source/PR GitHub web/API/browser gates passed. Local verification passed 241 repository tests, 65 guards, 17 browser journeys, native lint, zero audit vulnerabilities and Worker dry run. Six model/store regressions, one visual matrix and two native menu/cancel/archive/restore journeys passed. All 72 state captures and 39 interaction captures were reviewed. iOS tests, archive and signing ran locally only; physical-device acceptance remains unverified.

The archive matches its 633-file source manifest. Signature, version, Apple entitlement, privacy/assets, production service URL and debug-override exclusion passed. Apple accepted the upload at **12:09:36 UTC on 3 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 29 again.** The known WebRTC dSYM warning limits framework crash symbolication. No API deployment was needed; existing live health, TLS, private API denial and public-site rendering/calculator/pilot checks passed.

App Store Connect then redirected to an authentication failure, and its sign-in widget remained loading in the existing and a fresh Chrome tab. User sign-in has been requested. **Processing completion, saved notes and internal group distribution are not yet verified.** Build 28 remains the current verified release. [Release receipt](../artifacts/releases/testflight-build-29.json); [live receipt](../artifacts/releases/build-29-live-health.json).

## Build 28 — distributed to Margaret Internal

Build **0.1.0 (28)** replaces Note options with **Take a photo**, **Choose photos** and **Attach files**. Notes can contain attachments without writing. Selected files can be previewed/removed; drafts and pending retries retain their exact files across restart. Saved attachments open in Quick Look. The limit is five files and 5 MiB total, with resized photos. [Review](reviews/2026-11-03-note-attachments.md); [What to Test](release-notes/0.1.0-28.md).

[PR #4](https://github.com/steven-khimba/Margaret/pull/4), source **acfe680**, is merged into main **88d403b** with an identical source tree. Local verification passed **241 tests in 58 files, 65 guards and 17 browser journeys**, native lint, zero audit vulnerabilities and Worker dry run. Local native model regression passed 22 tests with one explicit physical-device protection skip; four visual tests produced 88 reviewed state captures. Light/dark maximum-text interaction evidence covers pickers, keyboard, draft restart, photo-only saving, image preview, saved-file restart and recovery. All iOS builds, testing, archive and signing ran locally only. Source PR and merged-main GitHub web/API/browser checks passed. The duplicate push workflow's two Miniflare socket failures and [PR #5](https://github.com/steven-khimba/Margaret/pull/5)'s exact-byte assertion fix are retained in the receipt. This verification-only change passed 241 local tests and both GitHub source/PR gates, and is merged as **98730c1**. It keeps the same coverage and deadline; shipped application/API sources are unchanged.

The matching API is deployed as Worker **7345572f-d041-44ef-990f-55eccff8b9da**. Its additive private SQLite file storage preserves existing notes; full-size migration/replay and access isolation passed locally. Live HTTPS, rendered sign-in, exact assets, private API denial and the public calculator/pilot checks passed. No authenticated production attachment mutation was used as a release probe. [Live receipt](../artifacts/releases/cloudflare-build-28-live.json).

The locally signed archive matches its **631-file** source manifest. Signature, version, Apple entitlement, privacy/assets, production service URL and debug override exclusion were verified. Apple accepted the upload at **01:37:30 UTC on 3 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 28 again.** At **01:42:12 UTC**, App Store Connect showed **Build 28 — Testing — Margaret Internal**, testing notes **Saved**, with the existing **one tester**. No testers or permissions were added. Camera capture, external Files-provider selection, protection attributes and installation on a physical iPhone remain acceptance checks. The existing WebRTC dSYM warning limits framework crash symbolication. [Release receipt](../artifacts/releases/testflight-build-28.json).

## Build 27 — distributed to Margaret Internal

Build **0.1.0 (27)** puts **Save** inline inside the Address field, matching **Find** beside Eircode, and gives **Open in Maps** its own full-width outlined action. Accessibility text stacks each field's compact action beneath its editor. The shared Maps action also applies when adding a job and to read-only job addresses. [What to Test](release-notes/0.1.0-27.md); [review](reviews/2026-11-03-inline-address-save.md).

Source **7699938** was merged to main as **6ce5ef8** through [PR #3](https://github.com/steven-khimba/Margaret/pull/3); their trees are identical. Verification passed 235 repository tests, 65 guard assertions, 16 browser journeys, eight focused native visual/reload/lookup/store tests and two actual simulator save/reopen/Maps journeys, including dark maximum text. All 90 native captures were reviewed. The initial light interaction run failed after a test helper dismissed the keyboard before a second dismissal; the corrected final journeys passed. Native lint, audit with zero vulnerabilities and Worker dry run passed. Source, PR and merged main GitHub web/API and browser checks passed. Every native build, test, archive and signing step ran locally only.

No API deployment is required: API, web, domain and database source are unchanged. The existing live HTTPS origin passed health and three anonymous private-route denial checks, including archived jobs. [Live health receipt](../artifacts/releases/build-27-live-health.json).

The locally signed archive matched its 615-file source manifest. Apple accepted the upload at **00:13:53 UTC on 3 November 2026**, with **EXPORT SUCCEEDED**. **Do not upload build 27 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 27 — Testing — Margaret Internal**, with the existing **one tester**, verified at **00:18:56 UTC** through the Codex browser. No testers or permissions were added. Evidence: [distribution](../artifacts/releases/testflight-build-27-distributed.png) and [saved notes and group](../artifacts/releases/testflight-build-27-group-and-notes.png). The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device acceptance remains unverified. [Release receipt](../artifacts/releases/testflight-build-27.json).

## Build 26 — distributed to Margaret Internal

Build **0.1.0 (26)** adds **Archive job**, confirmation/cancel, **Archived jobs** and **Restore job** on iOS and web. Notes, documents and the original work stage are retained. Owners and admins can archive and restore; crew access remains limited to assigned jobs. [What to Test](release-notes/0.1.0-26.md); [review](reviews/2026-11-02-job-archive.md).

Source **c816dbb** was merged to main as **e420b6d** through [PR #2](https://github.com/steven-khimba/Margaret/pull/2); their source trees are identical. Verification passed 235 repository tests, 65 guard assertions, 16 browser journeys, 23 focused local native regression/visual tests and two actual simulator archive/cancel/restore journeys, including dark maximum text. SwiftLint, audit with zero vulnerabilities and the Worker dry run passed. GitHub web/API and browser checks passed on the source, PR and merged main. Every native build, test, archive and signing step ran locally only. The earlier failed combined simulator run and the successful separate final runs are retained honestly in the receipt.

The matching API is live as Worker **2b7cc8d2-9be8-4806-93ed-c5b18121da60**. Live TLS, health, rendered sign-in, exact assets, private-route denial and marketing calculator/pilot checks passed. Existing workspaces receive additive archive metadata without resetting records or changing credentials. No real customer job was archived during verification. [Live backend receipt](../artifacts/releases/cloudflare-build-26-live.json).

The signed archive matched its 613-file source manifest. Apple accepted the upload at **23:52:16 UTC on 2 November 2026**, with **EXPORT SUCCEEDED**. **Do not upload build 26 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 26 — Testing — Margaret Internal**, with the existing **one tester**, verified at **23:57 UTC** through the Codex browser. No testers or permissions were added. Evidence: [distribution](../artifacts/releases/testflight-build-26-distributed.png) and [saved notes and group](../artifacts/releases/testflight-build-26-group-and-notes.png). The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device acceptance and an authenticated production archive mutation remain unverified. [Release receipt](../artifacts/releases/testflight-build-26.json).

## Build 25 — distributed to Margaret Internal

Build **0.1.0 (25)** adds editable business contact details, VAT, payment instructions and default terms, and replaces the native Memory section with a simple **Forget memories** button. It also includes the completed document/PDF and reviewed call-note, automatic document-draft, call-ending and private transcript improvements. [What to Test](release-notes/0.1.0-25.md); [review](reviews/2026-11-02-build-25.md).

Source **1914a60** was merged to main through [PR #1](https://github.com/steven-khimba/Margaret/pull/1). Verification passed 231 repository tests, 65 guard assertions, 15 browser journeys, all 218 native tests across the original run and one isolated recovery, and two native interaction journeys with an additional dark maximum-text repeat. The original notebook screenshot test exited with signal kill; the unchanged-source recovery passed. Both results are retained. SwiftLint, audit with zero vulnerabilities and the Worker dry run passed. GitHub checks passed on the branch, PR and merged main. All native builds, tests, archive and signing ran locally only.

The matching API is live as Worker **38e6aeef-33a9-468c-ac0c-2994922a8939**. Live TLS, health, rendered sign-in, exact assets, private-route denial and the separate marketing calculator/pilot checks passed. Existing notes receive additive version/status support; no business data reset or credential change occurred. [Live backend receipt](../artifacts/releases/cloudflare-build-25-live.json).

The signed archive matched its 596-file source manifest. Apple accepted the upload at **23:01:37 UTC on 2 November 2026**, with **EXPORT SUCCEEDED**. **Do not upload build 25 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 25 — Testing — Margaret Internal**, with the existing **one tester**, verified at **23:05 UTC** through the Codex browser. No testers or permissions were added. Evidence: [distribution](../artifacts/releases/testflight-build-25-distributed.png) and [saved notes and group](../artifacts/releases/testflight-build-25-group-and-notes.png). The existing WebRTC dSYM warning remains. Physical-device acceptance and live goodbye playback remain unverified. [Release receipt](../artifacts/releases/testflight-build-25.json).

## Build 24 — distributed to Margaret Internal

Build **0.1.0 (24)** removes Customize PDF style and the style editor from Review document. PDF styling stays in Settings. View draft PDF, Export PDF, Edit draft and approval authorization retain their existing behavior. [What to Test](release-notes/0.1.0-24.md); [review](reviews/2026-11-02-build-24.md).

Source **a1332ea** is committed and pushed. Verification passed 213 repository tests, 65 guard assertions, 14 browser journeys and 16 local native tests, plus SwiftLint, audit with zero vulnerabilities and a Worker dry run. Actual simulator screenshots cover the changed review screen in both themes and regular/maximum text, including disabled approval and PDF sheets. All native builds, tests, archive and signing ran locally.

The signed archive matched its source manifest. Apple accepted the upload at **22:08:32 UTC on 2 November 2026** with **EXPORT SUCCEEDED**. **Do not upload build 24 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 24 — Testing — Margaret Internal**, with the existing **one tester**, verified at **22:14 UTC on 2 November 2026** through the Codex browser. No testers or permissions were added. Evidence: [distribution](../artifacts/releases/testflight-build-24-distributed.jpg) and [saved notes and group](../artifacts/releases/testflight-build-24-group-and-notes.jpg). The existing WebRTC dSYM warning remains. Physical-device acceptance is unverified. [Receipt](../artifacts/releases/testflight-build-24.json). No API deployment was required; live HTTPS health returned 200 and anonymous private-route access returned 401.

## Build 23 — distributed to Margaret Internal

Build **0.1.0 (23)** fixes draft-save feedback hidden below the long document form. Validation now appears beside Save and clears when editing resumes. **View draft PDF** is visible after saving; approved records expose **View original PDF**. The preview renders the actual verified PDF and includes Export PDF.

The isolated release passed 213 repository tests, 65 guard assertions, 14 browser journeys, native lint, audit with zero vulnerabilities and the Worker dry run. All 196 native tests passed across the full run and focused recovery (the first run had a missing simulator microphone permission and one killed visual test). Three interaction journeys passed, including light and maximum-text dark invoice save/retry/PDF flows. Retry retained one operation and one invoice. [Review](reviews/2026-11-02-build-23.md); [What to Test](release-notes/0.1.0-23.md).

The archive was built and signed locally from application source **c02ee0f**; later verification commits only correct the UI-test gestures and locators. Apple accepted the upload with **EXPORT SUCCEEDED**. **Do not upload build 23 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 23 — Testing — Margaret Internal**, with the existing **one tester**, verified at **21:50 UTC on 2 November 2026** through the Codex browser after the user completed Apple sign-in. No testers or permissions were added. Evidence: [distribution](../artifacts/releases/testflight-build-23-distributed.jpg) and [saved notes and group](../artifacts/releases/testflight-build-23-group-and-notes.jpg). Physical-device acceptance remains unverified. The existing WebRTC dSYM warning remains. [Receipt](../artifacts/releases/testflight-build-23.json).

## Build 22 — distributed to Margaret Internal

Build **0.1.0 (22)** keeps the job weather image at a stable size when Customer and address expands or collapses. Its warning badge follows the visible panel edge. [What to Test](release-notes/0.1.0-22.md).

The pilot calling allowance is already **100 starts per business per UTC calendar month** on Worker **86daa021-fa3d-4376-8aa7-22afa1cfa76d**, with existing usage retained. Provider deadlines are released when requests finish, while timeout and unknown-outcome protections remain in place. [Live service receipt](../artifacts/releases/cloudflare-voice-allowance-live.json).

Source **5cc02d0** is committed and pushed. All **213 repository tests, 65 guard assertions, 14 browser journeys, 195 local native tests and two local simulator interaction journeys** passed, along with native lint, zero audit vulnerabilities and the Worker dry run. [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41521694064) passed. Native visual fixtures cover both themes and accessibility text; 25 fresh interaction screenshots were reviewed. [Review](reviews/2026-11-02-build-22.md).

The locally signed archive matched its **561-file source manifest** before upload. Apple accepted build **22** at **20:50:05 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`; the upload log reports that the package is processing. **Do not upload build 22 again.** The known WebRTC dSYM warning remains. [Release receipt](../artifacts/releases/testflight-build-22.json).

Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 22 — Testing — Margaret Internal**, with the existing **one tester**, verified at **21:14 UTC on 2 November 2026**. Distribution was completed through Chrome using the existing saved Apple sign-in. No testers or permissions were added. The unchanged archive executable hash was rechecked; the fresh `npm run check` passed all 213 repository tests and 65 guard assertions, audit found zero vulnerabilities, and the Worker dry run passed. Live HTTPS health and anonymous private-route denial also passed. Native simulator and signing evidence remains the local evidence recorded above. Physical-device installation and a new authenticated production call remain unverified. Evidence: [distribution](../artifacts/releases/testflight-build-22-distributed.jpg) and [group and saved notes](../artifacts/releases/testflight-build-22-group-and-notes.jpg).

## Build 21 — distributed to Margaret Internal

Build **0.1.0 (21)** moves Business and bank details and Your PDF style into Settings, expands native weather conditions, preserves pending job/note saves across restart and delayed responses, and continues long document text across PDF pages. The 30-minute device weather cache remains in place. [Review](reviews/2026-11-02-build-21.md); [What to Test](release-notes/0.1.0-21.md).

Signed application source **29be406** is committed and pushed. Verification passed **201 repository tests, 65 guard assertions, 14 browser journeys, all 195 local native tests and four local simulator interaction journeys**, plus native lint, zero audit vulnerabilities and the Worker dry run. Actual simulator review covered both themes, accessibility text, pending/stale drafts, save recovery, delayed responses and Settings navigation. The unchanged Documents implementation retains its reviewed keyboard, disabled/error and sheet coverage. [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41512371883) passed; every iOS build, test, archive and signing step ran locally.

The matching API is live as Worker **00b646de-6da6-44f9-b5f0-e51f48ca4640**, deployed at **19:50 UTC**. HTTPS, exact web assets, rendered sign-in, private-route denial and marketing render/calculator/pilot checks passed. No database schema, credentials or feature flags changed. [Live receipt](../artifacts/releases/cloudflare-build-21-live.json).

The locally signed archive matched its **557-file source manifest** immediately before upload. Apple accepted it at **19:51:45 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 21 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 21 — Testing — Margaret Internal**, with the existing **one tester**, verified at **19:57 UTC**. No testers or permissions were added. The existing WebRTC dSYM warning limits framework crash symbolication. Authenticated production provider acceptance and physical iPhone installation remain unverified. [Release receipt](../artifacts/releases/testflight-build-21.json).

## Weather service update — 2 November 2026

The atmospheric weather renderer is live as Worker **abdaaa5b-c59d-4eb2-add8-460deeb0b5d5**, deployed at **19:20 UTC** from **3ac8b9c**. Build 20 already supports its PNG contract, so no new TestFlight upload is required. Reopen the job after its existing 30-minute artwork cache expires. The isolated release passed 193 repository tests, 65 guards, 11 browser journeys and 27 local native weather tests, plus audit, dry-run and live checks. Physical-device acceptance remains unverified. [Review](reviews/2026-11-02-weather-service.md); [receipt](../artifacts/releases/weather-service-2026-11-02.json).

## Build 20 — distributed to Margaret Internal

Build **0.1.0 (20)** simplifies the address sheet to Eircode with an inline Find action, Address, a compact Open in Maps link and Save address. Repeated customer/job headings and routine explanatory copy are removed. Find stacks beneath the Eircode at accessibility text sizes. Shared fields also simplify Add a job. [Review](reviews/2026-11-02-build-20.md); [What to Test](release-notes/0.1.0-20.md).

Signed application source **6a9cd96** is committed and pushed. The final gate passed **179 repository tests, 65 guard assertions and 11 browser journeys**; native lint, zero audit vulnerabilities and the Worker dry run passed. Eight focused native tests and both regular/maximum-text address interaction journeys passed. The latter needed two test-gesture corrections, retained in the review and receipt; all assertions remain enabled and application sources are unchanged by verification commit **5b53562**. Actual simulator images cover light/dark themes, maximum text, empty/error/busy/disabled states and keyboards. Apple Maps received the public fixture address.

The archive was built and signed locally from a 613-file source manifest matching **6a9cd96**. [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41496339547) passed; all native checks and builds ran locally. No backend deployment was needed; existing live HTTPS health and anonymous API denial passed. Apple accepted the upload at **18:11:15 UTC on 2 November 2026** with `EXPORT SUCCEEDED`. **Do not upload build 20 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 20 — Testing — Margaret Internal**, with the existing **one tester**, verified at **18:16 UTC**. No testers or permissions were added. The final verification commit’s [web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41497923018) also passed. The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device acceptance remains unverified. [Release receipt](../artifacts/releases/testflight-build-20.json).

## Build 19 — distributed to Margaret Internal

Build **0.1.0 (19)** removes weather credits from the job list and notebook, retaining them under Weather credits in Settings. Customer and address share one collapsed row; a tap reveals both existing actions. Planned time remains outside the disclosure. At accessibility text sizes, decorative row symbols give way to full-width labels. [Review](reviews/2026-11-02-build-19.md); [What to Test](release-notes/0.1.0-19.md).

Source **5c8ccd7** is committed and pushed. The isolated final source passed **179 repository tests, 65 guard assertions and 11 browser journeys**, native lint, zero audit vulnerabilities and Worker dry run. The initial native suite passed all **176 tests** and four customer/address interaction journeys; the final typography adjustment passed **21 native visual tests** and the maximum-text customer journey. Actual simulator screenshots were reviewed for regular/maximum text, both themes, expanded/collapsed details, Settings, error/disabled states and keyboards.

The 604-file source manifest matches the locally built and signed archive. Both [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41494010867) passed. All iOS checks, builds, archives and signing ran locally. No backend deployment, schema, credentials or feature flags changed. The existing API passed HTTPS health and anonymous private-route denial. Apple accepted the upload at **17:49:53 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 19 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 19 — Testing — Margaret Internal**, with the existing **one tester**, verified at **17:54 UTC**. No testers or permissions were added. The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device acceptance remains unverified. [Release receipt](../artifacts/releases/testflight-build-19.json).

## Build 18 — distributed to Margaret Internal

Build **0.1.0 (18)** shares forecasts across approximately **10 km-wide cells** in both directions. Latitude-adjusted longitude spacing keeps the cells comparable in size. The 30-minute device cache and full-job weather windows stay unchanged. Older builds retain their existing grid during the update. [Review](reviews/2026-11-02-build-18.md); [What to Test](release-notes/0.1.0-18.md).

Source **4404c2c** is committed and pushed. The frozen source passed **179 repository tests, 65 guard assertions, 11 browser journeys and all 176 local native tests**, native lint, zero audit vulnerabilities and a Worker dry run. All 144 weather screenshots match build 17's reviewed matrix. Both [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41490165425) passed. Every iOS test, archive and signing step ran locally.

The matching API is live as Worker **a1b81b2c-c0ec-4e3c-b550-aa5ebab40863**. HTTPS, rendered sign-in, exact assets, private-route denial and marketing calculator/pilot checks passed. A public-area MET Norway request returned the expected new grid coordinates. No schema, credentials or feature flags changed. [Live receipt](../artifacts/releases/cloudflare-build-18-live.json).

The locally signed archive embeds the live service origin; version, signature, Apple entitlement, privacy metadata and debug-override exclusion are verified. Apple accepted the upload at **17:28:04 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 18 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 18 — Testing — Margaret Internal**, with the existing **one tester**, verified at **17:32 UTC**. No testers or permissions were added. The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device weather/cache acceptance remains unverified. [Release receipt](../artifacts/releases/testflight-build-18.json).

## Build 17 — distributed to Margaret Internal

Build **0.1.0 (17)** makes the job weather easier to see and caches successful/partial forecasts and artwork on the device for 30 minutes, including across navigation, refresh and app restart. Rain remains visible through blended weather changes. Changing the job context uses its own forecast. [Review](reviews/2026-11-02-build-17.md); [What to Test](release-notes/0.1.0-17.md).

Source **774a535** is committed and pushed. The frozen source passed **174 repository tests, 65 guard assertions, 11 browser journeys and all 173 local native tests**, plus native lint, zero audit vulnerabilities and a Worker dry run. The final foreground-resume adjustment passed 40 focused weather tests, including 16 visual cases with 144 simulator screenshots. Both [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41486891211) passed. Every iOS build, test, archive and signing step ran locally.

The matching renderer is live as Worker **652cfcf7-b83c-412c-866a-353a587936b8**. HTTPS, exact asset hashes, rendered sign-in, anonymous API denial and the marketing calculator/pilot boundary passed. No schema, credentials or feature flags changed. [Live receipt](../artifacts/releases/cloudflare-build-17-live.json).

Apple accepted the signed upload at **17:06:48 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 17 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 17 — Testing — Margaret Internal**, with the existing **one tester**. No testers or permissions were added. The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device weather/cache acceptance remains unverified. [Release receipt](../artifacts/releases/testflight-build-17.json).

## Build 16 — distributed to Margaret Internal

Build **0.1.0 (16)** adds subtle weather backgrounds across the full job duration, customer records, native Gmail connections and private commercial document drafts, PDF review and exact-content approval. The API renders the weather image; web and Android workspace weather views are not connected yet. [Review](reviews/2026-11-02-build-16.md); [What to Test](release-notes/0.1.0-16.md).

Application source **135d1b5** is committed and pushed. The frozen source passed **174 repository tests, 65 guard assertions, 11 browser journeys and all 165 native tests**, plus native lint, zero audit vulnerabilities and a Worker dry run. A test-only compiler compatibility fix passed all 16 local weather visual cases. Commit **530f651** records the user's local-only iOS build policy and limits CI database fixture startup concurrency; application and API sources are unchanged. The complete local gate also passed with the CI setting. Native tests, signing and the archive ran locally. Both [GitHub web/API and browser checks](https://github.com/steven-khimba/Margaret/actions/runs/41467975595) passed on commit **530f651**.

The matching API is live as Worker **852b7350-3e51-4af8-90d4-972c4f2ed2d8**. Existing workspaces receive additive schema support without resetting records or changing credentials. HTTPS, rendered sign-in, exact asset hashes, anonymous private-route denial, and the separate marketing calculator and pilot boundary passed. Voice stays enabled; automatic learning and text generation stay disabled. [Live backend receipt](../artifacts/releases/cloudflare-build-16-live.json).

Apple accepted the signed upload at **15:02:31 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 16 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 16 — Testing — Margaret Internal**, with the existing **one tester**. No testers or permissions were added. The existing WebRTC dSYM warning limits framework crash symbolication. Physical-device audio, photo import/export and live provider acceptance remain unverified. [Release receipt](../artifacts/releases/testflight-build-16.json).

## Build 15 — distributed to Margaret Internal

Build **0.1.0 (15)** fixes the discarded startup event that blocked the spoken welcome and audio controls. Customer, address and planned time now share one compact job section, with larger-text spacing and full accessible labels. [Review](reviews/2026-11-02-build-15.md); [What to Test](release-notes/0.1.0-15.md).

Source **be20c60** is committed and pushed. The release was frozen separately from concurrent checkout work. Exact-source checks passed **142 repository tests, 65 guard assertions, 10 browser journeys and 105 native tests**, native lint, zero audit vulnerabilities and a Worker dry run. The earlier interaction review covered four native UI journeys, light/dark, maximum text, sheets and keyboards. All three source CI jobs passed; the web/API job initially hit database-fixture timeouts and passed on unchanged-source retry. No tests, timeouts or application sources were changed for that retry.

Apple accepted the signed upload at **13:17:28 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 15 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 15 — Testing — Margaret Internal**, with the existing **one tester**. No testers were added or group permissions changed. Evidence: `artifacts/releases/testflight-build-15-distributed.jpg` and `testflight-build-15-group-and-notes.jpg`. The existing WebRTC dSYM warning limits framework crash symbolication. Physical iPhone microphone, earpiece, speaker and Bluetooth acceptance remain unverified. [Release receipt](../artifacts/releases/testflight-build-15.json).

The existing production backend remains Worker **a71db2a9-2cf0-443e-afa7-76236b384666**, with voice enabled and automatic learning/text generation disabled. This native fix required no backend deployment, migrations or credential changes. Live service health, HTTPS and anonymous workspace-API denial were checked before archiving.

## Build 14 — distributed to Margaret Internal

Build **0.1.0 (14)** adds live code/number/detail read-back beneath the orb, automatic listening-mode selection with a manual override, county and Dublin district presets, and optional frozen on-screen confirmation. The call screen removes its generic assistant/task/exit text. Margaret opens with one warm question appropriate to Irish local time, then listens. [Review](reviews/2026-11-02-build-14.md); [What to Test](release-notes/0.1.0-14.md).

Source **3cf6255** is committed and pushed. Preflight passed **141 repository tests, 65 guard assertions, 10 browser journeys**, native lint, zero audit vulnerabilities and a Worker dry run. Focused native state, parsing, lifecycle and rendered-screen suites passed; the latest call-opening pass recorded **12 tests and 206 simulator attachments**. All three source CI jobs passed: web/API, browser and iOS, including **103 native tests with zero failures**.

The matching backend is live as Worker **a71db2a9-2cf0-443e-afa7-76236b384666**. Live HTTPS health, rendered sign-in page, matching web asset hash, anonymous private-API denial, and the separate marketing calculator/pilot checks passed. Voice stays enabled; automatic learning and text generation stay disabled. There are no database migrations or credential changes.

Apple accepted the signed upload at **12:35:30 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 14 again.** Processing is complete, testing notes show **Saved**, and App Store Connect shows **Build 14 — Testing — Margaret Internal**, with the existing **one tester**, verified at **12:42 UTC**. No testers were added or group permissions changed. The existing third-party WebRTC dSYM warning still limits framework crash symbolication. Physical iPhone installation, live greeting playback and speech recognition quality remain unverified. [Release receipt](../artifacts/releases/testflight-build-14.json); [live backend evidence](../artifacts/releases/cloudflare-build-14-live.json).

## Build 13 — distributed to Margaret Internal

Build **0.1.0 (13)** adds the job notebook, call orb, Eircode/address lookup and Maps, planned job times, weather tools and spoken Eircode checking. The review fixed Reduce Motion wiring, expired forecast display, address-field synchronization, an unavailable symbol, concurrent forecast flooding and Worker-incompatible fetch settings. [Review](reviews/2026-11-02-build-13.md); [What to Test](release-notes/0.1.0-13.md).

The weather provider is called at most once per area per hour for each business, shared across jobs. Area cells are 0.05 degrees (approximately 5 km north/south); forecasts and failed-attempt reservations survive object eviction in private business storage. Unknown precipitation percentages remain unknown. The cache contains no customer names, job identifiers or addresses.

Source **3098fe0** is committed and pushed. Local verification passed **137 repository tests, 65 guard assertions, 10 browser journeys, six native UI journeys**, native lint, zero audit vulnerabilities and a Worker dry run. The complete earlier native pass recorded 82 tests; targeted final regressions cover the added address reload, request queue, hourly area matching, voice weather and actual rendered screens. The stronger permission-aware audio test also passes locally. The first CI run recorded a CoreAudio RPC timeout; verification commit **0b0273c** prepares simulator microphone permission and strengthens the test. Application sources are unchanged from the signed archive. All three CI jobs passed on verification commit **0b0273c**, including **84 native tests with zero failures** and the real-permission native handoff test. See the receipt for final CI results and preserved initial failures.

The matching backend is live as Worker **1ec62217-624e-45f4-9e13-6ee206b7ee08**. Live TLS, matching asset hash, rendered sign-in page, health and anonymous private-API denial passed, as did the separate marketing renderer/calculator/pilot checks. Automatic learning and text generation remain disabled. A live provider smoke used a public Dublin area; route/storage/provider-response fixtures and simulator evidence do not establish authenticated production customer writes or physical iPhone voice acceptance.

Apple accepted the signed archive at **11:18:57 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. Processing is complete and testing notes show **Saved**. **Do not upload build 13 again.** App Store Connect shows **Build 13 — Testing — Margaret Internal**, with the existing **one tester** and testing notes **Saved**. No testers or group permissions were added. Evidence: `artifacts/releases/testflight-build-13-distributed.png` and `testflight-build-13-notes-saved.png`. The existing third-party WebRTC dSYM warning remains; it limits framework crash symbolication. [Release receipt](../artifacts/releases/testflight-build-13.json); [live backend evidence](../artifacts/releases/cloudflare-build-13-live.json).

## Build 12 — distributed to Margaret Internal

The user requested commit, push and TestFlight distribution on 2 November 2026, after disclosure of the simulator audio handoff timeout. Build 12 removes the pre-call setup screen, adds direct ringing, moves microphone/camera permissions into sign-in, and keeps job calls pinned to their customer context. [What to Test](release-notes/0.1.0-12.md).

The local gate passed 119 tests and 65 guard assertions; all 10 browser journeys and both native UI journeys passed. The native suite recorded 46 passing tests and one Core Audio handoff timeout. The failing test remains enabled. Physical-device audio acceptance is outstanding. Apple accepted build **0.1.0 (12)** at **00:28:02 UTC on 2 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 12 again.** Apple processing is complete. On 2 November 2026 at 07:04 UTC, App Store Connect showed **Build 12 — Testing — Margaret Internal**, with the existing one tester and testing notes **Saved**. Distribution was completed through Chrome native controls after the dedicated browser tool reported an access error. No testers were added or group settings changed. Evidence: `artifacts/releases/testflight-build-12-notes-saved.png` and `artifacts/releases/testflight-build-12-distributed.png`. Physical-device installation remains unverified.

Source **9a099bd** is committed and pushed; all three GitHub CI jobs passed. The signed archive embeds the live HTTPS origin, native Apple entitlement, camera/microphone purpose strings and privacy resources, and excludes both debug overrides. The matching customer-isolation API is live as Worker **990414a1-5a2e-49e1-a6fe-8c03ec7f11e6**, with automatic learning and text generation disabled. Live TLS, asset hash, health and anonymous API denial passed; the separate marketing render/calculator/pilot checks passed. [Release receipt](../artifacts/releases/testflight-build-12.json).

## Build 11 — distributed to Margaret Internal

Apple accepted **0.1.0 (11)** at **22:25:20 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. Processing completed, testing notes show **Saved**, and App Store Connect shows **Build 11 — Testing — Margaret Internal**, with one existing tester. **Do not upload build 11 again.** Evidence: `artifacts/releases/testflight-build-11-distributed.png` and `testflight-build-11-notes-saved.png`.

Source commit **5dcee6e** passed all GitHub CI jobs: iOS, browser and web/API. The release retains the matching backend with voice enabled; automatic learning and text generation remain disabled. Physical iPhone audio/routing acceptance remains unverified.

Build **0.1.0 (11)** adds an explicit Sendable completion handler for native WebRTC across Xcode SDK versions. The native SDK itself now has a regression test that creates an audio-only SDP offer and completes its callbacks successfully. Build 10 remains available; build 11 is the current candidate and matches the corrected source. Runtime behaviour and backend configuration otherwise remain unchanged. [What to Test](release-notes/0.1.0-11.md).

## Build 10 — distributed to Margaret Internal

Apple accepted **0.1.0 (10)** at **22:10:45 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. **Do not upload build 10 again.** Apple finished processing, What to Test shows **Saved**, and the iOS Builds page shows **Build 10 — Testing — Margaret Internal**, with one existing tester. No new testers or permissions were added.

Build **0.1.0 (10)** carries the verified voice release below and adds the camera-purpose metadata required by the WebRTC SDK. Margaret makes audio-only calls and does not request camera access. Build 9 was accepted for upload but failed Apple processing with **90683**, missing `NSCameraUsageDescription`; it was never distributed. Evidence: `artifacts/releases/testflight-build-9-failed.png`.

The final build 10 archive contains the camera and microphone purpose strings, native Apple entitlement, privacy manifests and live HTTPS service origin. Signature and exclusion of the debug auth URL passed. Application behaviour is unchanged from the final simulator-tested source. [What to Test](release-notes/0.1.0-10.md); receipt: `artifacts/releases/testflight-build-10.json`.

## Build 9 — failed processing, superseded by build 10

Build **0.1.0 (9)** adds **Call Margaret**, native WebRTC audio, call-context selection, microphone/mute/speaker controls and explicit review before saving a job by voice. Uncertain saves retain their operation key. The account and memory screens refresh server membership after business creation and provide keyboard Done and distinct correction-sheet close controls. [What to Test](release-notes/0.1.0-9.md); exact frozen source and signed archive: `artifacts/releases/testflight-build-9.json`.

The matching API is live as Worker **3a42cf77-733c-4bbd-bb51-9e87f8b81cdd**, with a restricted server-only OpenAI key and voice enabled. Automatic learning and text generation remain disabled. A real OpenAI WebRTC call through the frozen Worker in local workerd saved one sample enquiry in private SQLite and confirmed hangup; this used recorded speech and an isolated workspace, not an iPhone microphone. Live HTTPS health, rendered app/asset hash, anonymous API denial and the separate marketing calculator passed.

Release checks passed: `npm run check` (103 tests, 65 guard assertions), eight browser journeys, native lint, zero audit vulnerabilities and the Worker dry run. Thirty-three native unit tests passed. Five existing light UI journeys passed, and the corrected owner/memory keyboard/error journey passed on final source; screenshots cover light/dark and maximum text. Initial failing runs are retained in the receipt alongside their successful corrections. The simulator evidence does not establish physical-device installation, microphone, Bluetooth or earpiece acceptance.

Apple accepted build 9 at **22:02:30 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. Apple subsequently rejected processing for the missing camera-purpose string. **Do not upload build 9 again; build 10 supersedes it.** The upload reported a missing WebRTC framework dSYM warning; the app package was accepted, while framework crash symbolication is limited.

## Build 8 — distributed to Margaret Internal

Build **0.1.0 (8)** removes routine job/note success messages. Loading uses reserved header space and button overlays, and saved notes sit below the composer. Useful errors, draft recovery and Undo remain available. [What to Test](release-notes/0.1.0-8.md); release receipt: `artifacts/releases/testflight-build-8.json`.

Apple accepted **0.1.0 (8)** at **20:32:21 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. Do not upload build 8 again. Apple finished processing, the testing notes show **Saved**, and the iOS Builds page shows **Build 8 — Testing — Margaret Internal**, with the existing one tester. Evidence: `artifacts/releases/testflight-build-8-distributed.png` and `artifacts/releases/testflight-build-8-notes-saved.png`.

Preflight passed: `npm run check` (81 tests, 65 guard assertions), seven browser journeys, native lint, zero audit vulnerabilities and the Worker dry run. The final simulator runs passed 18 native unit tests, six light UI journeys and three dark UI journeys. The held-request regression verifies identical editor and Save note frames through loading and delayed saving in both themes. Maximum accessibility text, keyboard, errors, Undo and relaunch were reviewed. See `.taste-skill/stable-layout/review.md`.

The signed archive embeds the live HTTPS service origin and retains native Apple Sign In. Signature, version, bundle, icon/privacy resources, Apple entitlement/provisioning and exclusion of the debug URL override passed. No production backend code changed for this release. The existing live service passed HTTPS health and anonymous API denial checks. Physical-device installation and layout remain unverified.

## Previous build 7 — distributed to Margaret Internal

Apple accepted **0.1.0 (7)** at **19:46:16 UTC on 1 November 2026**, and Xcode completed with `EXPORT SUCCEEDED`. Do not upload build 7 again. Apple finished processing. App Store Connect now shows **Build 7 — Testing — Margaret Internal**, with the existing one tester; the testing notes show **Saved**. Browser access was restored and the final assignment was completed without adding testers or changing permissions. [What to Test](release-notes/0.1.0-7.md); release receipt: `artifacts/releases/testflight-build-7.json`. Evidence: `artifacts/releases/testflight-build-7-distributed.png` and `artifacts/releases/testflight-build-7-notes-saved.png`.

Apple sign-in now uses the native iOS authorization controller directly over Margaret. The welcome says “Continue with:” once above Apple, Google, Microsoft and Email. The signed archive and provisioning profile both contain `com.apple.developer.applesignin`, and the HTTPS application origin is embedded. The source snapshot and hashes are recorded in the receipt; this release includes the checked uncommitted source.

Preflight passed: `npm run check` (81 tests, 65 guard assertions), seven browser journeys, SwiftLint/Kotlin checks, zero audit vulnerabilities and the Worker dry run. The preceding native verification passed 18 unit tests and native Apple presentation/dismissal tests in light, dark and maximum accessibility text. The simulators have no Apple account, so native credential issuance and real-device login remain unverified.

The backend audience update is live as Worker version `200de03f-4020-4560-a9ec-43b5aca9bfec`, with HTTPS, rendered-page, checked-asset, invalid-token rejection and private-API denial checks passed. The separate marketing calculator and API denial passed too. See `artifacts/releases/cloudflare-build-7-live.json`.

## Previous build 6 — distributed to Margaret Internal

Apple accepted the upload at **19:17:46 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. Apple finished processing, the testing notes show **Saved**, and the iOS Builds page shows **Build 6 — Testing — Margaret Internal**. The existing group has one tester; no testers or permissions were added. Evidence: `artifacts/releases/testflight-build-6-notes-saved.jpg` and `artifacts/releases/testflight-build-6-distributed.jpg`. Do not upload build 6 again.

Build **0.1.0 (6)** fixes late note-save completion clearing a newer draft after navigation. Pending saves now remain visible across job views and prevent duplicate submissions; saved notes refresh when completion arrives. The current welcome also includes the separately requested Continue with buttons. [What to Test](release-notes/0.1.0-6.md).

Preflight passed: `npm run check` (79 tests, 65 guard assertions), seven browser journeys, SwiftLint/Kotlin checks, all 13 native unit tests, five native UI journeys and a separate dark-mode delayed-save regression. The simulator tests cover large text, uncertain-save feedback, navigation and app restart. Screenshots and the visual review are in `.taste-skill/review-fixes/`. Audit reported zero vulnerabilities and the Worker dry run passed.

The signed archive, HTTPS service URL, icon, privacy manifest and release configuration were verified. Native sources still matched the recorded source hashes immediately before upload. Exact source and binary hashes are in `artifacts/releases/testflight-build-6.json`. Tests used isolated fixture ports because another user-requested design task was running in the same checkout; production code and security configuration were unchanged by that isolation.

The web/API fixes are live on `margaret-api.stevenkearney.workers.dev`: Gmail accepts both existing SQLite hexadecimal connection generations and UUIDs, and quote/assistant retries retain the original idempotency key after an uncertain response. Worker version: `f87703fb-21a7-4241-b64b-cd337320f91e`. See [Cloudflare verification](cloudflare-setup.md). Provider regressions used fixtures. Live workspace/provider sign-in and physical-device installation remain unverified.

## Previous build 5 — distributed to Margaret Internal

Apple accepted **0.1.0 (5)** at **18:49:37 UTC on 1 November 2026**, with `EXPORT SUCCEEDED`. Apple finished processing, the testing notes show **Saved**, and the iOS Builds page shows **Build 5 — Testing — Margaret Internal**. The existing group has one tester; no testers or permissions were added. Evidence: `artifacts/releases/testflight-build-5-notes-saved.jpg` and `artifacts/releases/testflight-build-5-distributed.jpg`. Do not upload build 5 again.

Welcome now contains just **Margaret.** and plain Apple, Google, Microsoft and Email links. Email opens its own full-screen flow with Back; the entry is preserved when returning. Provider links call the existing external authentication flows directly. The tagline, Get started button and provider disclosure are removed. [What to Test](release-notes/0.1.0-5.md); screenshot review: `.taste-skill/welcome-links/review.md`.

Verification: `npm run check` (77 tests, 65 guard assertions), five browser journeys, SwiftLint, all 12 native unit tests and four native UI journeys, plus dark portrait/landscape. Changed screens were reviewed at normal and maximum accessibility text. Audit found zero vulnerabilities and Worker dry run passed. The signed build, HTTPS service URL, icon, privacy manifest and release configuration were verified; exact source and binary hashes are in `artifacts/releases/testflight-build-5.json`. No Worker was published. Live provider/workspace sign-in and physical-device installation remain unverified.

## Previous build 4 — distributed to Margaret Internal

Apple accepted **0.1.0 (4)** at **18:35:13 UTC on 1 November 2026**. Xcode completed with `EXPORT SUCCEEDED`. Apple finished processing, the testing notes show **Saved**, and the iOS Builds page shows **Build 4 — Testing — Margaret Internal**. The existing group has one tester; no testers or permissions were added. Evidence: `artifacts/releases/testflight-build-4-notes-saved.jpg` and `artifacts/releases/testflight-build-4-distributed.jpg`. Do not upload build 4 again.

The app now uses one native design system across welcome, sign-in, business setup/selection, jobs, enquiry entry, notes and account. Email leads sign-in, compact sheets expand when needed, fields retain their labels, and editable screens share one keyboard Done control. Saved notes and drafts have separate sections; the recent job is not duplicated in the other-jobs list. See the [native design rules](native-design.md), `.taste-skill/app-review/review.md` and [What to Test](release-notes/0.1.0-4.md).

The signed release archive's bundle ID, version/build, Apple team, HTTPS service origin, icon, privacy manifest and exclusion of the Debug authentication override were verified. Exact source and executable hashes are recorded in `artifacts/releases/testflight-build-4.json`; this release includes the current uncommitted iOS source.

Preflight passed: `npm run check` (77 tests and 65 guard assertions), five browser journeys, SwiftLint, all 12 native unit tests and four native UI journeys. The complete maximum-text journey passed on a 390-point light iPhone and a 440-point dark iPhone; portrait/landscape and all screen screenshots were reviewed. The final simulator suite ran sequentially on a fresh fixture server after concurrent runs reached the unchanged email-code rate limit. Audit found zero vulnerabilities; Worker dry run passed. Live HTTPS health returned 200 and anonymous jobs access returned 401 with valid TLS. No Worker was published in this design pass. These checks do not establish live workspace/provider sign-in or physical-device installation.

## Previous build 3 — distributed to Margaret Internal

Apple accepted **0.1.0 (3)** at **17:32:07 UTC on 1 November 2026** and reported “Uploaded package is processing”. Xcode completed with `EXPORT SUCCEEDED`. The new native welcome uses a centred wordmark, one primary Apple action and a separate sheet for Google, Microsoft and email codes. [What to Test](release-notes/0.1.0-3.md) is saved in App Store Connect; the portal shows **Saved**.

The archive’s bundle ID, build/version, Apple team, HTTPS backend, signature, icon and privacy manifest were verified. The release binary excludes the Debug-only authentication URL override. The release includes the current uncommitted iOS source; its exact source snapshot and per-file hashes are recorded in `artifacts/releases/testflight-build-3.json`, alongside the executable hash. The snapshot is `apps/ios/.build/releases/Margaret-0.1.0-3-source.tar.gz`.

Preflight passed: `npm run check` (68 tests and 46 guard assertions), five browser journeys, SwiftLint, all 12 native unit tests, zero moderate-or-higher audit findings, and the Worker dry run. Three native UI journeys and the final welcome layout review passed during the preceding design task. Live HTTPS health returned 200, and anonymous jobs access returned 401 with valid TLS. These checks do not establish live account or provider sign-in.

**Distribution verified on 1 November 2026:** Apple finished processing build 3, and it is assigned to the existing **Margaret Internal** group with one tester. The iOS Builds page shows **Build 3 — Testing — Margaret Internal**. Evidence is saved in `artifacts/releases/testflight-build-3-notes-saved.jpg` and `artifacts/releases/testflight-build-3-distributed.jpg`. The Codex in-app browser connection recovered and completed the assignment. No new testers were invited or group settings changed. Physical-device installation and live workspace sign-in remain unverified. Do not upload build 3 again.

## Previous build 2

**Distributed to `stevenkearney@gmail.com`; invitation received in Gmail.** Apple accepted build 0.1.0 (2) at 16:35 UTC on 1 November 2026. The signed archive embeds `https://margaret-api.stevenkearney.workers.dev`; signature, bundle ID, version/build, icon and privacy manifest were verified. The source is commit `c30cc34aab6fe65d39c79ea4bbce863303549c36`, whose GitHub web/API, browser and native checks all passed.

The Apple listing is **Margaret: Jobs & Notes**, app ID **6829481757**, SKU `margaret-ios`, English (UK), with limited user access. Apple rejected the bare name Margaret because another app already uses it; the on-device display name is still Margaret. [Open TestFlight](https://appstoreconnect.apple.com/teams/4ab1d8e0-03b2-4974-9e79-8ff2b317eab8/apps/6829481757/testflight/ios). Upload evidence is saved in `artifacts/releases/testflight-build-2.json`, `testflight-build-2-processing.jpg` and `testflight-build-2-notes-saved.jpg`. Margaret Internal contains 1 tester and 1 build, with automatic distribution disabled. On 1 November 2026, the user approved adding Margaret to the existing Gmail account’s Developer/Customer Support app access. Apple shows `stevenkearney@gmail.com` as Invited; the TestFlight invitation arrived in its Gmail inbox at 17:06:20 UTC. The group build row still reports Ready to Test. Evidence: `testflight-build-2-invited.jpg` and `testflight-build-2-distributed.jpg`. Installation and tester acceptance have not been verified.

The application backend is **not ready for use**: successful live sign-in/workspace verification and social-provider credentials remain pending. Live email delivery has been verified. The Cloudflare-only business backend is deployed; anonymous API requests now correctly return 401. See the [Cloudflare setup receipt](cloudflare-setup.md). The project default `MARGARET_SERVICE_URL` remains blank; this archive supplied the deployed application origin explicitly. The release URL guard checks syntax, not service readiness. The invitation does not establish successful physical-device installation or live workspace access.

Browser access now works. The in-app browser has a valid Apple session; Chrome's Apple sign-in stalled. Cloudflare account sign-in is available. The uploaded build is available through the internal tester invitation; backend verification remains incomplete.

## Changes in build 2

- A quieter welcome, everyday form labels and a bottom “Add a job” action.
- Return to the last job opened in this account and business.
- Open a newly saved job immediately, with clear save feedback and native haptics.
- Keep unfinished enquiries and notes across relaunch, with Undo after clearing a note draft.
- Preserve note text when a save cannot be confirmed, and offer a way to check saved notes before retrying.
- Move sign-out and the current pilot limitations into Your account.

Local drafts use atomic file writes with iOS complete file protection, are excluded from backups, and are scoped by service, user and business. They remain on this device after sign-out and are only shown again after the same account authenticates into the same business. Saved jobs and notes come from the authenticated backend. Draft persistence is not cloud backup or offline submission; the app reports local storage failures without claiming the draft is safely on disk.

## Release prerequisites

1. Provision the private application Worker with D1 authentication, Cloudflare Email delivery, provider credentials, the D1 business directory and private SQLite Durable Objects described in [authentication setup](authentication.md). Verify real sign-in, business creation and tenant isolation at the HTTPS application origin.
2. Completed: app record created, candidate archived and signed, and build 2 uploaded for internal testing only. Do not upload build number 2 again after successful acceptance.
3. Completed: Apple marked the build Ready to Test and the [beta notes](release-notes/0.1.0-2.md) were saved, with the backend limitation explicit.
4. Completed: build 2 is assigned to Margaret Internal and the requested Gmail tester is Invited, with inbox receipt verified. The group build row reports Ready to Test; physical-device installation and live sign-in remain unverified.

## Verification and release commands

```sh
npm run check
npm run test:e2e
npm audit --audit-level=moderate
npm exec -w @margaret/api -- wrangler deploy --dry-run
xcodegen generate --spec apps/ios/project.yml
```

For simulator UI tests, start `node --import tsx tests/e2e/server.ts` on port 8799. Keep simulator signing enabled for Keychain access. Run the `AuthSessionTests`, `WorkspaceMemoryTests` and `MargaretUITests` targets; the older standalone `PilotRepositoryTests` file-protection assertion has a separate known simulator limitation. For an isolated fixture on another port, forward its URL into XCTestRunner with `TEST_RUNNER_MARGARET_NATIVE_TEST_URL=http://127.0.0.1:PORT`; an unprefixed shell variable does not reach the runner. The test inbox and simulated note failure are outside the production application graph. The `-collect-test-diagnostics never` option avoids lengthy optional simulator diagnostic collection; test results and screenshot attachments are still saved.

Once a live origin is verified, set `MARGARET_SERVICE_URL` to that origin in the archive command:

```sh
xcodebuild -project apps/ios/Margaret.xcodeproj -scheme Margaret \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath apps/ios/.build/releases/Margaret-0.1.0-2.xcarchive \
  MARGARET_SERVICE_URL="$MARGARET_SERVICE_URL" \
  -allowProvisioningUpdates archive

xcodebuild -exportArchive \
  -archivePath apps/ios/.build/releases/Margaret-0.1.0-2.xcarchive \
  -exportPath apps/ios/.build/releases/upload-2 \
  -exportOptionsPlist apps/ios/ExportOptions-TestFlight.plist \
  -allowProvisioningUpdates
```

The export command uploads to Apple. Before running it, verify bundle ID, version/build, embedded HTTPS service origin, signature, icon and privacy manifest. A successful upload must still be followed by processing and tester-group verification.

## Historical build 1

Build 0.1.0 (1) was a standalone on-device pilot predating mandatory authentication. Its signed archive and IPA remain under `apps/ios/.build/releases/`, with a local `release-receipt.json`. It was not uploaded because the matching App Store Connect app record was missing. Those artifacts do not contain the current authentication or friendly-flow changes and must not be substituted for build 2.
