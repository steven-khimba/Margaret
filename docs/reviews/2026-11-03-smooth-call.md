# Voice job continuity and native text-size guard

The 14:12 call on 3 November exposed broken task continuity: a new customer led into an existing-job picker, supplied details were requested again, temporary code capture outlived its purpose, a newly saved job needed selecting again, planned time could not be changed, and goodbye was held open. The transcript remains private and ignored under `.data/diagnostics`; no real customer details were copied into fixtures or this review.

## Result

A general business call carries the exact newly saved job/customer/context identifiers into document, note and planned-time reviews. Calls originally pinned to a customer/job retain that boundary. Complete estimates save a draft and open its PDF, then a completed PDF can yield to the next task. Phone details are reviewed with the new job and normalized transactionally using the verified business country. Existing customer phones are edited through the customer record.

Code capture is reserved for explicit checking/spelling or unclear details. Confirmation and transitions close its panel; an explicit stop tool closes it without promising to disable call transcription. The native transport also routes completed note tools to the existing review coordinator. Planned time has a separate explicit review and atomic idempotency receipt, with tenant, actor, customer context and version checks. Cancellation after an ambiguous save never claims that nothing was saved. Goodbye can end the audio while unfinished review state is cleared.

Both voice instruction layers retain clear details and corrections, distinguish “some day” from Sunday, accept “plus VAT” without another VAT question, ask one missing question at a time and keep ordinary speech to one or two short sentences. This policy follows the [official GPT-Live guidance](https://developers.openai.com/api/docs/guides/live-prompting) on explicit conversational behavior and tool handoffs.

## Review and text-size prevention

Manual review checked context handoff ordering, scoped calls, replay after lost replies, stale versions, archived jobs, explicit null versus missing time, draft result delivery, late saves after hangup and compatibility with older native capabilities. Review found and fixed a PDF handoff race: only a completed, reported and idle draft may yield its screen.

All native sheets and full-screen covers now use a shared presenter that explicitly forwards Dynamic Type. Local native lint and repository source checks reject direct presentation modifiers. The rejection suite includes direct sheets/covers, whitespace variants and allowed shared calls. A temporary direct-sheet probe was also rejected by the actual `npm run lint:ios` command; the clean source passes. Native tests exercise all four Boolean/item and sheet/full-screen combinations at normal, large and accessibility sizes, plus dismissal callbacks. `AGENTS.md` records the rule and forbids hiding layout problems by capping accessibility text.

## Verification and remaining acceptance

See `artifacts/reviews/smooth-call-2026-11-03/review.json` for the final local gate and simulator evidence. Backend tests include PostgreSQL and the private Cloudflare SQLite runtime; provider paths are mocked. Screenshots cover light/dark themes, accessibility text, reviews, loading, saving, errors, picker and empty states. The earlier New job menu review is recorded separately.

No backend deployment, native archive or TestFlight upload is part of this change. Real voice turn-taking, recognition of “some day”, prompt compliance and the reported audio cut-outs still require physical-device acceptance after release. The saved transcript alone cannot establish the cause of audio cut-outs.

The final repository gate passed: 253 tests across 62 files, 71 guard assertions, 17 browser journeys, no audit vulnerabilities and a Worker dry run. The broad native run passed 248 tests and skipped one, but four tests were killed with signal kill. All four passed in isolated reruns; the final isolated checkout passed 12 targeted methods, including all 16 text-size/presentation combinations. The cause of the broad-run process kills remains unverified. The scaled loading-indicator slot was visually rechecked after the final native build.
