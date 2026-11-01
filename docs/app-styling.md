# Shared app styling

Margaret’s web and iOS apps follow the [Ionic iOS 27 theme](https://ionic.io/blog/introducing-ionic-theme-ios27) as their visual reference. The user selected this direction; no random design direction was substituted. React and SwiftUI remain the implementation frameworks.

## Design decisions

- System typography, neutral grouped backgrounds, opaque rounded content surfaces and Margaret’s green accent.
- Glass is reserved for navigation and native primary controls. Quotes, amounts, notes and customer details remain on opaque surfaces.
- The web sidebar becomes a floating five-destination dock on phones and tablets. The menu also exposes workspace and account context. Navigation retains visible labels, keyboard access and current-page semantics.
- Web sheets, search fields and grouped lists follow the same radius and spacing system. Native lists, forms, navigation and sheets use SwiftUI’s adaptive system components. Native glass buttons have a bordered fallback on iOS 17–25.
- Both apps adapt to light and dark appearance. Web controls respect reduced motion, increased contrast and reduced transparency; native components use system accessibility behavior and Dynamic Type.
- The existing working-day briefing remains the organizing element: what needs attention, which job to open, and what needs approval. Jobs answer where the work stands; the notebook holds the job details; approvals show the exact content and price; settings state which connections are available.

Web tokens live in `apps/web/src/theme.css`; shell, content and forms have separate stylesheets. Native shared styling lives in `apps/ios/Sources/MargaretTheme.swift`; the home, enquiry and notebook are separate views. No framework or theme package was added.

## Visual review

Before/after captures and additional dark-mode screens are under `.taste-skill/ionic/`. The production web build was inspected at 1440, 768 and 390px, with a separate 320px increased-contrast check. The inspector reported zero findings with explicit allowances for the requested glass navigation, its inset edge highlight, and iOS-sized mobile titles. Static lint warnings concern those same intentional materials and button highlights.

The final review found aligned content edges, consistent grouped surfaces and legible light/dark controls. Real workflow counts and quote totals remain computed from stored records; no display-only statistics were added. The dock stays available while content scrolls and has bottom scroll clearance. The native home was reviewed in light, dark and accessibility text sizes on the iPhone Duo simulator. All sample customers shown in captures belong to temporary local visual review or automated tests; none were added to app source.

## Verification boundaries

The web quality gate and three browser journeys cover the quote lifecycle, phone memory/navigation, and direct dock navigation with dark-mode enquiry/note forms, keyboard activation and narrow-screen overflow. The native UI journey created an enquiry, saved a note, relaunched and verified persistence in both light and dark simulator runs.

The complete native suite also exposed an existing file-protection assertion: the simulator returns no `protectionKey` attribute for the saved file. Three other repository tests passed. The protection code and assertion were retained; physical-device verification is outstanding.

Disk exhaustion interrupted Xcode’s final report writing on the second native run after its UI test had passed. The user requested retaining the npm download cache. Only disposable databases created for this visual review were removed. No deployment, physical-device or TestFlight verification was performed for this styling change.

## iPhone 18 Pro Max verification

On 1 November 2026, the user requested replacing the Duo simulator with Pro Max. The Duo-only iOS 27.1 runtime and primary Duo device were removed, and the compatible iOS 27.0 (24A434) runtime was installed. The npm cache was retained. Margaret’s previous simulator container was backed up under `.data/simulator-backups/duo-margaret-2026-11-01/`, and its Application Support records were restored into the new device. The separate old Margaret Release Checks device remains registered but unavailable without its previous runtime.

The iPhone 18 Pro Max simulator (`98ADD33B-9E35-4569-8026-91C33BB1223B`) built and ran Margaret successfully. The enquiry, note, and persistence UI journey passed with zero failures; the complete report was saved to `/tmp/margaret-promax-ui.xcresult`. Exported workflow screenshots and home captures are in `.taste-skill/ionic/pro-max/`. Visual review covered the home, enquiry form with keyboard, saved note, dark home, and accessibility-extra-large home. No clipping or overlapping controls were observed in those captures. Appearance and text size were restored to light and large after review.

This is simulator evidence; physical-device and landscape verification remain outstanding. No application source changes were needed for this check, and the earlier native file-protection unit-test limitation was not retested.

## Label cleanup

Removed the repeated Margaret introduction, generic web subtitles and date line, workspace captions and slogan, mobile duplicate view label, duplicate list counts, and repeated memory confirmation captions. The enquiry form no longer labels its fields collectively as “The job details”; native list and note headings are shorter, and the job screen no longer repeats the home’s pilot notice. Form labels, accessible control names, customer details, job status, quote versions, prices, and connection state remain visible.

Validation: `npm run check`, all three browser journeys, and the iPhone 18 Pro Max enquiry/note persistence UI test passed. The native report is `/tmp/margaret-labels-ui.xcresult`; web and native review captures are under `.taste-skill/labels/`. This change is local and has not been deployed.

Final web inspection at 1440, 768, and 390px reported zero failures. Its one desktop warning concerns the differing heights of the briefing and summary: these independent panels intentionally fit their contents instead of padding the shorter briefing with empty space. All six final web captures and all three native workflow captures were reviewed.

## Required sign-in

The web and iOS entry screens now offer Apple, Google, Microsoft and one-time email code sign-in, using the existing grouped surfaces and system typography. Access to the workspace requires a verified session. Updated screenshots and validation boundaries are described in `docs/authentication.md`; prior standalone simulator captures above remain historical.

## Minimal native welcome

The native sign-in screen now uses a centred Margaret wordmark in the system serif, an unboxed welcome, one primary Apple action and a secondary “More ways to sign in” action. Google, Microsoft and the email-code form open in a native sheet. Sending a code simplifies the sheet to the code task. Typed email and code values survive sheet dismissal. Busy states prevent duplicate actions and dismissal; errors stay beside the sign-in controls. The backend and provider integrations are unchanged.

The design-taste app direction is Editorial greeting, seed `1318796537`, with no redraws. It adapts the existing system palette and type to a single native column; the serif has one job, Margaret’s name. The idea is less admin expressed as one decision at a time. Controls have at least 56pt targets, feedback respects reduced motion, and Dynamic Type can wrap and scroll. Native navigation retains the existing OS material. Review notes and screenshots are under `.taste-skill/welcome/`; no imagery or invented product data was added.

Verification: `npm run check` passed, including 68 tests and 46 guard assertions. All five browser journeys passed. SwiftLint reported zero violations, and the signed simulator build passed. The three native UI tests passed, covering email-code sign-in, preserving an email across sheet dismissal, business setup, job/note recovery, sign-out, maximum accessibility text and portrait/landscape layouts (`/tmp/margaret-welcome-ui-final.xcresult`). After a final text-contrast adjustment, the focused portrait/landscape test passed again (`/tmp/margaret-welcome-layout-verified.xcresult`). Visual review covered 390pt and 440pt portrait screens and 956pt landscape, in light/dark appearance and large text. The full-screen capture helper avoids XCTest’s incorrectly cropped landscape app screenshots.

This is local and simulator evidence using the test backend. The browser-only taste inspector and linter cannot inspect SwiftUI, so no DOM inspection pass is claimed. No live provider acceptance, physical-device installation, deployment or TestFlight update was performed.
