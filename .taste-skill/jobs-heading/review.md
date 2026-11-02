# Jobs heading review

Scope: native HomeView and its existing job-entry flow. Retained MargaretTheme, MargaretComponents, adaptive system type, serif wordmark and neutral surfaces. This is a section change within the existing direction; no direction draw or redraw. Browser DOM inspection and the taste source linter do not support SwiftUI, so no browser design gate is claimed.

## Inventory and question

- Objects are jobs with a title, customer, enquiry status and optional date/weather.
- A new account may have no jobs; the supplied screen has two.
- Returning contractors use their iPhone to call Margaret or reopen a job.
- Last-opened work stays first, without being duplicated.
- Written job entry remains available for each account state.
- An unfinished enquiry is a recoverable draft, not another job.
- The account control remains in the Margaret header.
- Call Margaret remains the one primary fixed action.
- Synthetic local fixtures exercise two jobs, empty, loading, failed refresh and a draft.
- The question is: which job do I want to return to, or do I need to add one?

## Before

The supplied iPhone screenshot divides two jobs between Pick up where you left off and Other jobs. The second heading repeats the list's purpose. Add a job sits below the primary action, distant from the jobs it creates.

## Round 1

Seen in one second: Margaret's jobs and a single call action.
Idea (one sentence): Keep every job in one notebook list with written entry beside its heading.
Live thing: open a job, add one, resume an enquiry draft or call Margaret.
Layout words by section: product header=wordmark / jobs=heading with action and flat list / bottom=single action.
Scores: design 7.5 · usability 8.5 · creativity 6 · content 8 → overall 7.6.
Caps applied: creativity capped at 6 for a familiar list pattern; marketing photography/motion criteria do not apply to a native notebook list.
Top three problems (most visible first), each with the screenshot it shows in and the fix:
1. Supplied before screenshot: two headings fragment two jobs. Replaced with Jobs and one list.
2. Supplied before screenshot: written entry is detached below the call action. Moved into the section heading using the shared secondary style, with a 44-point minimum target.
3. home-draft-light-accessibility.png: the full draft label needs more width than a title row offers at maximum text. Stack the action below Jobs at accessibility sizes; retain scrolling for the jobs.

## Final screenshot review

Reviewed all 30 final Home captures: jobs, draft, empty, loading and failed refresh in light/dark and regular/maximum accessibility text, including lower scroll positions. Regular captures keep Add a job on the heading row. Maximum-text captures stack it without truncation; the fixed call action remains available. The last-opened fixture job leads and the other appears once. The loading action is disabled.

Also reviewed 32 existing Enquiry visual captures covering restored-customer, loading, unavailable-customer and offline states in both themes and text sizes. These render existing form states; authenticated UI journey screenshots separately establish sheet/keyboard interaction. Existing raw system-network-error wording on home and verbose customer-picker wording are outside this heading change.

Screenshots are simulator fixtures, not live customer writes or a physical-device release. No deployment or TestFlight submission is part of this change.

## Verification boundaries

- `npm run check` passed: 151 tests, all 65 positive/negative guard assertions, formatting, lint, types, contracts, builds and artifact checks.
- `npm run test:e2e` passed all 10 browser journeys on isolated ports 8894/5294.
- Home and enquiry visual suites passed in the simulator. The home suite recorded 30 screenshots across five states, two themes and regular/maximum text.
- The signed light-mode native journey passed draft recovery, relaunch, job creation, note recovery, the two-job heading action and duplicate checks, reopening the recent job, account sheet and sign-out.
- Native lint passed with zero violations in the isolated native snapshot (95 files).
- The shared integrated simulator app build passed after concurrent document source files were available.

Authenticated simulator journeys use a frozen native copy containing these heading/style/test changes and the pre-existing enquiry/memory work. Concurrent document/voice additions were excluded from that snapshot, including the independent Documents navigation addition to HomeView. This keeps the verification specific to this task. The first interaction attempt used an unforwarded fixture URL; the next unsigned build could not complete native sign-in. Correctly forwarded `TEST_RUNNER_MARGARET_NATIVE_TEST_URL` and the normal signed simulator build resolved those harness issues. They are not reported as passing runs.

[Actual two-job simulator screenshot](journey-light/jobs-with-heading-action.png) · [Draft at maximum text](home-draft-light-accessibility.png) · [Dark layout](home-jobs-dark-regular.png).

The signed dark-mode maximum-accessibility-text journey also passed all draft, job, note, sheet, keyboard, relaunch and sign-out interactions. Reviewed all 24 light journey captures and all 24 dark maximum-text journey captures. Heading controls remain reachable; job entry and account sheets use the existing native layout. Native journeys were sequential against the same isolated fixture server, with the existing authentication limiter enabled. The server was stopped and the simulator appearance restored after verification.

## Follow-up: hide enquiry status

The user requested removal of the Enquiry status text. The shared job row now omits that caption when status is enquiry; other statuses retain their existing rendering. The Home visual suite passed against the shared checkout, and all 30 current light/dark, regular/maximum-text captures were reviewed in no-enquiry/. Jobs now show title and customer without the redundant caption. The current independent Documents navigation is visible in these newer captures. This is a caption removal within the retained direction, with no visual-system redraw.

Follow-up verification passed: current shared-checkout HomeVisualTests, npm run check (152 tests and 65 guard assertions) and all 10 browser journeys. The initial full check overlapped another run's intentionally violating guard fixture and passed after those fixtures were removed by their owning run. Three new document JSON fixtures were formatted with Prettier; no document behaviour was changed for this caption removal.
