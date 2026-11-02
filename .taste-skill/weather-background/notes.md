# Weather inside the job

Keep the existing Margaret notebook direction and typography; this is a local refinement, not a new shell. The question is: what will it be like to work on this job? The job itself carries the sky. Conditions are semantic data, so blue/grey sky and sun/rain artwork are appropriate here despite the otherwise neutral screen.

The screen contains job title, customer, site, internal start time and optional duration, individual edit actions, notes and Call Margaret. Fixtures are public Dublin addresses and synthetic jobs. No commercial approval or customer booking changes.

Composition: whole-job flat sky, cropped Meteocons at the upper right, no visible forecast prose or temperature, left-to-right proportionate weather changes for the actual work interval. Keep any rain visible with both texture and a wet Meteocon, including a one-percent shower in one hour of an eight-hour job. Icons are static: all weather information is visible immediately, including Reduce Motion.

Native simulator review replaces browser/DOM inspection because this is SwiftUI. The first review showed the oversized Meteocons needed lower contrast behind text; reduced their opacity in light and especially dark mode, while preserving rain texture. Screenshot capture now uses simulator point resolution and releases windows to avoid retaining hundreds of megabytes across the state matrix.

Verification isolates each simulator screenshot group in its own sequential test process; large batches and overlapping retries were interrupted. The static rain texture uses a native Shape path. All screenshot groups must pass before the receipt is finalized.

Final review: 16 screenshot groups passed across light, dark, regular and accessibility text. The attribution stacks at accessibility sizes so Meteocons remains unbroken. Period bands preserve job text contrast, rain stays visible in a mostly sunny job, and partial forecasts retain the known wet period. Actual calendar/time popovers and create/reopen/clear duration flow were reviewed on an isolated signed simulator. The duration is exposed as the choice accessibility value. All 17 forecast/voice-weather logic tests pass, including full-width remaining weather for an in-progress job.

The repository gate passed 170 tests and 65 guard assertions; the subsequent browser gate passed 11 journeys. Native data is synthetic, not live provider acceptance. Current receipts are in verification.json, native-groups.json and native-final.json. No deployment was performed.
