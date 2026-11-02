# Margaret: every native screen

## Scope and direction

Native iOS app, from app launch through account/sign-out. The web pilot and Android app are separate clients and were not redesigned in this pass. Reviewed the actual SwiftUI screens with XCUITest screenshots, the user's physical-device screenshot, and source tracing of each branch. The taste linter explicitly rejects Swift input; the browser DOM inspector cannot measure native controls. No browser inspection score is claimed.

Retained **Editorial greeting, seed 1318796537**, expanded to home/list/detail/settings. No random redraw. Kept adaptive system type and the established neutral/green palette. Native adaptation: 24-point margins, a single column, serif only for the wordmark, plain headers, and one flat action/field system. The old desktop-style panel treatment and OS glass button styling did not suit the user's request; shared controls now have a 12-point corner radius and 54-point minimum height.

Idea: Margaret's promise to keep small pieces of work together becomes one working notebook, with the same visual grammar from entering an email to saving a site note.

Product face: the serif Margaret wordmark, natural job/customer language, and the real last-opened job. Signature interaction: pick up the job and unfinished note where you left them. No decorative imagery, invented metrics or simulated production capability.

## Inventory

- Jobs carry a title, customer, optional site and status.
- Notes belong to one job; saved notes and an unsaved note are different objects.
- A returning user has a last-opened job, not a fabricated dashboard summary.
- New accounts can have no jobs at all.
- The app is used on an iPhone, often with its keyboard open.
- A business membership selects the workspace; a user can own one business and belong to another.
- Authentication uses a short-lived email code; external providers remain configuration-dependent.
- Enquiry and note drafts survive relaunch and are scoped to the account/business.
- A failed save can have an unknown outcome; the UI keeps the draft and offers reconciliation.
- The account page must state the pilot's real limitations.

## ROUND 1 — before

Seen in one second: rounded containers and similarly weighted controls.
Idea: a quiet welcome that did not extend into the working app.
Live thing: persistent job and note drafts, visually buried in stock forms.
Layout words by section: welcome=centred greeting / sign-in=stack of pills / business=grouped form / jobs=duplicated recent card and list / enquiry=placeholder form / notes=nested form / account=grouped form.
Scores: design 4.5 · usability 6.0 · creativity 4.5 · content 7.5 → overall 5.3.
Caps applied: stock-kit identity; no imagery/motion caps apply to an app. Native glass and weak hierarchy are visible defects.
Top three problems:
1. Sign-in has two provider pills, an input and a disabled primary with almost the same shape/value, and a full-height empty sheet. Evidence: user screenshot and before/light/sign-in attachment. Lead with the email task, put providers behind a disclosure and size the sheet to the task.
2. Business/job fields lose their labels once populated; the working app and welcome use different action styles. Evidence: business setup keyboard and Add a job attachments. Use one labelled-field component and one button style everywhere.
3. Home repeats the recent job in two containers; notes mix saved text, draft, warning and action inside one grouped slab. Evidence: Pick up where you left off, Saved note and save-failure attachments. Separate actual objects with headings and space, without nested containers.

## ROUND 2 — shared system

Seen in one second: the current task and one action.
Idea: one working notebook across authentication and job work.
Live thing: the same real draft-recovery and last-job interaction, now easier to identify.
Layout words by section: welcome=greeting / sign-in=compact task sheet / business=labelled form / jobs=recent job then other jobs / enquiry=labelled form / notes=saved text then composer / account=labelled facts.
Scores: design 7.5 · usability 7.5 · creativity 6.5 · content 8.0 → overall 7.4.
Caps applied: a restrained, familiar native utility rather than a novel interface; no marketing-page image or animation requirements.
Top three problems:
1. At maximum Dynamic Type, Add a note and Done crowded each other. Evidence: after/dark-round1 Note keyboard. Move Done into a shared keyboard bar on every editable screen.
2. Field/action heights were two points apart. Centralise the 54-point minimum and 16-point vertical padding.
3. Destructive text used the system red, which is too light on white for small text. Add one contrast-aware semantic danger role and use it for sign-out and clear draft.

## ROUND 3 — keyboard and accessibility

Seen in one second: a labelled task, with the same plain header and flat actions.
Idea: one working notebook, carried through the full native journey.
Live thing: real draft persistence, clear/undo, save reconciliation and recent-job navigation.
Layout words by section: unchanged from round 2; the keyboard adds one shared Done bar.
Scores: design 7.5 · usability 8.0 · creativity 6.5 · content 8.0 → overall 7.5.
Caps applied: familiar native utility; this is deliberately restrained rather than a novel visual composition.
Resolved: Done has its own consistent keyboard bar, all fields/actions share the minimum height, and destructive text uses an adaptive contrast-aware colour. Business selection and account now share the same sign-out treatment. The maximum-text checks exposed two keyboard issues: the test could select the system Done key, and the sign-in sheet could lose focus tracking when that state lived in the parent welcome view. The sheet now owns its focus state, and the shared Done control has a unique accessibility identifier.
Remaining limits: long email addresses wrap heavily at maximum text size, and long forms need scrolling. Neither is hidden by reducing the user's text size. External authentication pages remain provider-owned. No remaining blocking visual inconsistency was found in the reviewed native screens.

## Coverage and boundaries

Before: 15 current light screenshots, plus the supplied dark-device sign-in screenshot and previous build-3 dark captures. After: welcome, email sign-in, provider disclosure, code entry, business setup, multiple-business selection, empty home, returning home, job form, job detail, keyboard, uncertain save, clear/undo, saved note, restored note, account and sign-out. Large text and landscape are exercised separately. Local sample data is Kearney Painting, Aoife Murphy, Hall and stairs, and a two-coat painting note; test email addresses use example.test. The second business is an isolated fixture membership, never a live invitation.

The brief opening/loading state and storage-warning branch were source-reviewed; the storage failure itself is covered by native unit tests. External Apple/Google/Microsoft web authentication UI is owned by those services, not restyled here, and live provider/workspace sign-in remains unverified. This design review does not establish real-device installation or production provider readiness.

## Enforcement

The source gate rejects new glass/gradient styling, stock grouped forms/filled button styles, and colour construction outside MargaretTheme. Positive and negative fixture tests prove the guard behaviour. Persistent labels, shared header targets and draft behaviours are exercised by native journeys. `docs/native-design.md` and AGENTS.md define how future screens use these components.

## Final verification

The release suite passed all 12 native unit tests and all four UI journeys on the 390-point iPhone 17e in light mode, including maximum Dynamic Type and landscape. The full maximum-text journey also passed separately on the 440-point iPhone 18 Pro Max in dark mode. All final screenshot contact sheets in `after/release-small-light` and `after/final-large-dark` were opened and reviewed. Earlier failed runs are retained as diagnostic evidence; they are not counted as passing checks. A concurrent run hit the unchanged email-code rate limit; the final suite used a fresh fixture server and ran sequentially.

Repository check: 77 tests and 65 guard assertions. Browser regression suite: five journeys passed. SwiftLint passed; npm audit found zero vulnerabilities; Worker dry run passed. No Worker was published by this design change.
