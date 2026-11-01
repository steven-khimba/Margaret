# Margaret native design

The iOS app is a working notebook for jobs and notes. Every screen should make its next action clear, with the same visual language from welcome to sign-out.

## Shared system

`apps/ios/Sources/MargaretTheme.swift` owns the colours, spacing and action style. `MargaretComponents.swift` owns the page, header, field, section, feedback and bottom action. Screens compose these components instead of defining their own kit.

- One neutral ground and one quiet field surface, adaptive to light and dark.
- Primary ink for content; adaptive ink at 68% for secondary words. Green means a confirmed outcome. Red is reserved for destructive actions.
- System sans for the interface; system serif only for the Margaret wordmark on welcome and home.
- A 24-point outer margin, a 600-point maximum content column and 28-point section spacing. Welcome keeps its narrower 420-point column.
- A 54-point minimum for fields and full-width actions. Text controls and navigation have at least a 44-point target. Controls grow with Dynamic Type rather than clipping their labels.
- A shared 12-point control radius. Primary actions have a solid inverted fill; secondary actions are text. Welcome uses the shared outlined variant to make alternative sign-in methods clearly tappable.
- One plain Done control above the keyboard on every editable screen, including email codes and site notes. Focus state controls its visibility.
- Persistent labels above fields, including job/customer/address inputs. Saved notes and the new-note editor are separate sections.
- One custom plain header treatment for full screens and sheets. The OS still supplies the keyboard, country menu, sheet presentation and external authentication UI.
- Account sheets open at medium height and can expand. Accessibility text opens them at full height. Email sign-in is a separate full-screen flow with Back; job entry uses a full sheet with scrollable content.
- Motion is press feedback and native navigation. Reduce Motion removes the custom press scale.
- Routine successful saves use the resulting content and haptic feedback, without a success message. Undo after clearing a draft and actionable errors remain available.
- Loading never inserts a row into the content. Headers that fetch data reserve a small progress slot, and saving buttons overlay the spinner on their resting label without changing their dimensions. Saved notes sit below the composer, so arriving notes cannot move the editor or Save note action.

## Screen questions

| Screen             | Question                                | Main action                                         |
| ------------------ | --------------------------------------- | --------------------------------------------------- |
| Welcome            | How do I sign in?                       | Choose a sign-in method                             |
| Sign in            | How do I get into my jobs?              | Email me a code                                     |
| Email code         | How do I finish signing in?             | Sign in                                             |
| Business setup     | Which business owns these jobs?         | Set up my business                                  |
| Business selection | Which business am I working on?         | Choose a business                                   |
| Jobs, empty        | How do I speak to Margaret?             | Call Margaret; written entry is secondary           |
| Jobs, populated    | How do I speak or return to work?       | Call Margaret; recent jobs and written entry remain |
| Call               | Is Margaret connected and listening?    | End call; mute and speaker are secondary            |
| Add a job          | What work needs remembering?            | Save job                                            |
| Job details        | What do I need to know and record here? | Save note                                           |
| Account            | Which account/business am I in?         | Sign out, kept separate from account details        |

Welcome contains the Margaret wordmark, a shared “Continue with:” label and four full-width buttons labelled “Apple”, “Google”, “Microsoft” and “Email”. Accessible button names retain the full “Continue with…” context. Apple uses the primary inverted fill; the alternatives use neutral outlines with 12-point gaps. There is no tagline or Get started button. Apple requests the native iOS authorization sheet; Google and Microsoft open their system authentication browser. Email opens a separate full-screen email/code flow. Provider configuration and live workspace access remain separate verification tasks.

## Enforcement and evidence

`tooling/native-policy.mjs`, called by the architecture gate in `npm run check`, rejects screen-local colour construction, glass/gradient surfaces and a return to grouped forms or stock filled button styles. `tooling/verify-guards.mjs` includes rejecting and accepting fixtures. These guards protect specific boundaries; they do not claim to measure the complete rendered design.

Native UI journeys exercise sign-in, multiple business memberships, empty jobs, persistent enquiry drafts, job creation, note editing, uncertain saves, draft clearing/undo, relaunch and sign-out. Screenshot review additionally checks hierarchy and alignment. Run simulator suites sequentially against a fresh fixture server: simultaneous sign-in journeys share the authentication service’s three-requests-per-minute email-code limit. Keep the limiter enabled; isolate test runs instead. Browser DOM inspection and the taste skill's source linter do not support SwiftUI; no DOM inspection pass is claimed.

The app-wide screenshot review lives in `.taste-skill/app-review/`, with before/after screenshots and a written critique. Sample customers, business names and notes in those captures are local test fixtures, not customer records.
