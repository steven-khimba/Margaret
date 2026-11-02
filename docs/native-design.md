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
- Persistent labels above fields, including job/customer/address inputs. The job notebook shows saved notes; Add note opens a separate editor sheet. An unfinished draft uses Continue note.
- One custom plain header treatment for full screens and sheets. The OS still supplies the keyboard, country menu, sheet presentation and external authentication UI.
- Account sheets open at medium height and can expand. Accessibility text opens them at full height. Email sign-in is a separate full-screen flow with Back; job entry uses a full sheet with scrollable content.
- Motion is press feedback and native navigation. Reduce Motion removes the custom press scale.
- Routine successful saves use the resulting content and haptic feedback, without a success message. Undo after clearing a draft and actionable errors remain available.
- Loading never inserts a row into the content. Headers that fetch data reserve a small progress slot, and saving buttons overlay the spinner on their resting label without changing their dimensions. The editor lives in its own sheet with a fixed bottom Save note action, so arriving notes cannot move it.

## Screen questions

| Screen             | Question                                  | Main action                                         |
| ------------------ | ----------------------------------------- | --------------------------------------------------- |
| Welcome            | How do I sign in?                         | Choose a sign-in method                             |
| Sign in            | How do I get into my jobs?                | Email me a code                                     |
| Email code         | How do I finish signing in?               | Sign in                                             |
| Business setup     | Which business owns these jobs?           | Set up my business                                  |
| Business selection | Which business am I working on?           | Choose a business                                   |
| Jobs, empty        | How do I speak to Margaret?               | Call Margaret; written entry is secondary           |
| Jobs, populated    | How do I speak or return to work?         | Call Margaret; recent jobs and written entry remain |
| Call               | Is Margaret connected and listening?      | End call; mute and speaker are secondary            |
| Add a job          | What work needs remembering?              | Save job                                            |
| Job notebook       | What do I need to know about this job?    | Add note or Continue note                           |
| Note editor        | What should I record for this customer?   | Save note                                           |
| Settings           | Which account and connections am I using? | Connections; sign out remains separate              |
| Connections        | Which Gmail mailbox can Margaret read?    | Connect or reconnect Gmail                          |

Home uses one Jobs section with the last-opened job first, followed by the remaining jobs without duplication. Add a job sits beside the Jobs heading and becomes Continue your draft when writing is unfinished. At accessibility text sizes this action stacks beneath the heading. Call Margaret is the sole fixed bottom action. The section action uses the shared compact secondary button style with a minimum 44-point target.

The home gear opens Settings, with account, business, Connections, memory, permissions and sign-out. Connections expands the sheet to full height and shows one Gmail mailbox for the selected business. Its primary bottom action starts Google consent or reconnects; removing stored access is a separate action with an account-specific confirmation. Only owners can manage connections. Configuration, read failure, cancellation and uncertain-disconnect states remain explicit, with controls disabled while busy or until status is verified. No custom keyboard fields are introduced; Google account entry stays in the system authentication browser. Native review evidence is in `.taste-skill/connections/`.

Welcome contains the Margaret wordmark, a shared “Continue with:” label and four full-width buttons labelled “Apple”, “Google”, “Microsoft” and “Email”. Accessible button names retain the full “Continue with…” context. Apple uses the primary inverted fill; the alternatives use neutral outlines with 12-point gaps. There is no tagline or Get started button. Apple requests the native iOS authorization sheet; Google and Microsoft open their system authentication browser. Email opens a separate full-screen email/code flow. Provider configuration and live workspace access remain separate verification tasks.

## Enforcement and evidence

`tooling/native-policy.mjs`, called by the architecture gate in `npm run check`, rejects screen-local colour construction, glass/gradient surfaces and a return to grouped forms or stock filled button styles. `tooling/verify-guards.mjs` includes rejecting and accepting fixtures. These guards protect specific boundaries; they do not claim to measure the complete rendered design.

Native UI journeys exercise sign-in, multiple business memberships, empty jobs, persistent enquiry drafts, job creation, note editing, uncertain saves, draft clearing/undo, relaunch and sign-out. Screenshot review additionally checks hierarchy and alignment. Run simulator suites sequentially against a fresh fixture server: simultaneous sign-in journeys share the authentication service’s three-requests-per-minute email-code limit. Keep the limiter enabled; isolate test runs instead. Browser DOM inspection and the taste skill's source linter do not support SwiftUI; no DOM inspection pass is claimed.

The app-wide screenshot review lives in `.taste-skill/app-review/`, with before/after screenshots and a written critique. Sample customers, business names and notes in those captures are local test fixtures, not customer records.

## Job notebook

The selected Notebook direction replaces the inline form. Job title leads, with no enquiry/status tag on the detail page. Customer and job address sit behind one collapsed “Customer and address” row. One tap expands both existing actions; another hides them. The planned time stays visible. These controls share one flat section with neutral symbols. Their full labels remain available to VoiceOver; repeated microheadings are absent. Symbol columns scale with Dynamic Type. An outlined Call Margaret action retains the fixed job/customer call context without a separate explanatory caption. Saved notes use flat rows, with real save dates when supplied by the server; legacy notes without dates remain readable. Empty and failed note reads have distinct states. The bottom Add note action only has supporting text when an unfinished draft needs attention.

Add note opens a large editor sheet labelled with the job and customer. Close keeps writing in the existing protected local draft; a successful unchanged save returns to the notebook. Note options holds a positive Use for future suggestions preference and explains that business learning must also be enabled. The preference maps to the existing exclusion flag. Stale-customer drafts remain blocked, clear/undo retains their original binding, and late saves neither remove newer writing nor dismiss a newer editor.

## Call orb

The call screen centres an original Canvas sphere of flowing filaments above the real connection status. Confirmed, unmuted calls use the existing confirmation accent; calling, muted and finished states are neutral. Outlined Mute and Speaker controls remain separate from the primary End call/Done action. Job/customer context stays visible below status when selected. Generic assistant and task hints and the app-exit sentence are absent from the call screen; the orb, real connection status and audio controls carry the interaction. Margaret opens with one short, warm, time-appropriate question, then listens.

The orb visualises connection state, rather than measured speech volume. Its TimelineView requests no more than 30 frames per second and pauses for Reduce Motion, muted/finished calls, inactive scenes and covering sheets. It uses existing theme roles with geometric strokes and flat page/control surfaces. Frame-comparison checks verify motion and freeze behaviour; simulator renders include light/dark, accessibility text, denied permission and review sheets.

Job addresses ask for an optional Eircode before manual full-address entry. A successful Apple lookup fills the address for review; failed or ambiguous results keep manual entry available. Job address is an explicit notebook row that opens an address sheet, with one primary Save address action and a neutral Open in Maps link for driving directions. Lookup requests cancel when the code, address or customer selection changes, on leaving the form, and after 20 seconds. Saving waits for an in-flight lookup. Existing-customer names remain tied to their explicit selection. Address edits use the job's customer context and current record version, and apply to that job only. While editing the address sheet, Done dismisses the keyboard and reveals Save address, leaving room for the active field at accessibility text sizes.

Planned times are optional internal job metadata. Date, time and optional duration use persistent MargaretField labels. A duration describes a continuous working window of up to 24 hours, including overnight work; an omitted duration does not imply an eight-hour day. Clearing the plan clears its duration. The current PostgreSQL and private SQLite schemas include `duration_minutes`; private workspaces add the optional column without resetting records. An existing local PostgreSQL installation needs the corresponding column before using the new API.

Weather is the background of each job in the list and notebook, with no forecast section, temperature row or disclosure. A blue sky wash and clearly visible Meteocons artwork distinguish clear weather from grey clouds and rain marks. Consecutive weather periods run left to right across the job in proportion to their duration, with feathered, slightly curved cloud boundaries instead of rectangular bands. Every overlapping provider period is checked; no morning/noon/evening sampling or daily averaging hides a short shower. Any non-zero precipitation probability, precipitation amount or wet condition symbol produces a rain/snow cue. A recognisable wet Meteocon remains visible even when its period is too narrow to draw a full icon. Unknown probability remains unknown in VoiceOver; it is never described as zero.

No duration means only the start period is known, marked with a small clock/question glyph. A missing later period leaves a neutral unknown portion while retaining any known rain. During a job, only the remaining hours are fetched. Expired, missing, past or out-of-range forecasts have a neutral background with a question mark; loading uses an ellipsis without changing layout. VoiceOver supplies actual period times, conditions and supplied probabilities. Source and artwork attribution are available under Weather credits in Settings; job-list and notebook footers have no credits. No weather text occupies the job itself.

The source Meteocons flat static SVG assets are from `https://cdn.meteocons.com/3.0.0-next.10/svg-static/flat/`, by Bas Milius, with the MIT licence included in the app. The authenticated `POST /api/weather/background` endpoint renders a bounded PNG from forecast periods, interval, dimensions and light/dark appearance. This is the single weather composition: iOS displays its pixels without redrawing them, and web/Android can consume the same image contract. Their existing workspace screens are not wired to weather yet. Native controls and page surfaces still use `MargaretTheme`; only the weather artwork blends. No HTML, SVG, customer content or external image URL is accepted by the renderer. It uses trusted Meteocons pixels generated by `scripts/weather-artwork-assets.ts`, with no browser or graphics runtime dependency. The native client validates the PNG dimensions; a delayed or unavailable image retains a known-rain cue. Forecasts and artwork are cached on the device for 30 minutes from receipt, including across screen changes, job-list refreshes and app restarts. Cache files use complete file protection, are excluded from backups, and are scoped to the service, signed-in person and business. Forecast keys also bind the job, customer context, address, planned time, timezone and duration. Partial forecasts keep the same 30-minute lifetime; failed fetches back off for 30 minutes in memory. Concurrent image requests share one download. An ended job loses its forecast without waiting for cache expiry. Static imagery also works with Reduce Motion. Weather requests do not create appointments, send messages, automatically change dates or write customer memories.

## Customer record

The customer row in a job opens a read-only customer record: name, phone, email and customer address. Call and WhatsApp are outlined actions beside the phone details; Directions opens the saved customer address. Missing or invalid contact details disable the corresponding action. Update customer details opens a separate large sheet with persistent field labels, keyboard Done and an explicit Save customer details action. The owner can access the existing customer-link change separately from that editor.

Customer edits bind to the same record ID and current customer version. They preserve job addresses, customer context, notes and unfinished writing; corrected names and emails update the copies on linked jobs. A failed or lost save reply requires reloading the saved record before another edit. Late reads cannot replace the customer selected by a newer job context.

Phones are stored in international format, using the verified business country for national numbers. Call uses the system telephone handoff. WhatsApp uses its [click-to-chat link](https://faq.whatsapp.com/5913398998672934) without a prewritten message. On iOS 18.4 and later, Directions uses Apple's [default navigation URL handler](https://developer.apple.com/documentation/mapkit/preparing-your-app-to-be-the-default-navigation-app); Apple Maps is the fallback when that handler is unavailable. These actions do not automatically place calls or send messages.

Existing private SQLite workspaces add the phone column without recreating their data. The fresh PostgreSQL schema includes it. An existing local PostgreSQL database needs `ALTER TABLE customers ADD COLUMN IF NOT EXISTS phone text NOT NULL DEFAULT '';` applied through its schema-owner connection before using the customer-contact API.

Weather artwork visual fixtures are server-produced PNG responses under `apps/ios/Tests/Fixtures/WeatherArtwork`. Existing sizes run offline. To record a new visual size, run `npx tsx scripts/preview-weather.ts`, run the native visual tests, and copy the resulting synthetic responses from `.taste-skill/weather-shared/responses` into the fixture directory before regenerating the Xcode project. This preview server binds only to localhost and never reads business data or calls a forecast provider.
