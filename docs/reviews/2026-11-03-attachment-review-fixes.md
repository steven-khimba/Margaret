# Attachment review fixes

All three findings from the review of `8a84fec` and `7de62bf` are fixed.

- The attachment reader receives the complete stored note after verifying its business, job and customer context. The live conversation also receives the confirmed saved text, rather than a later editable caption. Notes remain untrusted data and grant no commercial authority. Long notes are sent as ordered parts followed by the attachment result, with every encoded message within the existing 24,000-byte bound. Only the final message requests a spoken response; text is never silently truncated.
- Opening an estimate from its PDF selects that exact estimate when a batch has not been submitted, preserving its files and caption. An attempted batch retains its original operation and destination and clearly asks the caller to finish it first. Another job or a boundary outside the original pinned call cannot silently replace that selection.
- The picker reads every document page using the exact job/customer/context query, filters draft estimates, removes duplicate IDs and rejects repeated cursors. A specific supplied estimate is fetched and validated directly. Missing, changed or approved estimates block the estimate save; they never silently become a job note. The caller can explicitly choose another Save as option.

## Verification

- Local `npm run verify` passed: 259 tests in 63 files, 71 guard assertions, 17 browser journeys, zero audit vulnerabilities and Worker dry run. A final `npm run check` verifies the final source and review receipt.
- Native lint and source policy passed for 185 files.
- Sixteen attachment/recovery/wire tests passed, including the original eight tests, the three reproduced findings, later document pages, direct pinned-document validation, immutable retry payloads, approved-estimate rejection, repeated cursors, full saved-note delivery and long Unicode/control-character notes within the wire bound.
- Forty-six existing native voice/document/transport tests passed. Six visual test methods passed across separate local simulator runs, including the nested estimate sheet, retained files, unavailable-estimate recovery and all four light/dark/regular/accessibility call combinations.
- Simulator screenshots were inspected: [retained estimate files](../../artifacts/reviews/attachment-review-fixes-2026-11-03/retained-estimate-files.jpg) and [unavailable-estimate recovery](../../artifacts/reviews/attachment-review-fixes-2026-11-03/unavailable-estimate.jpg). Fixtures are synthetic; provider responses are mocked.
- Reviewed the final patch for scope binding, destination changes, retry identity, pagination termination, cancellation and message bounds. No remaining actionable findings from this review.

All checks and native builds ran locally. No deployment, archive, TestFlight upload or real-device/live-provider handoff was performed. Existing offline and model-upgrade work in the main checkout is preserved separately.
