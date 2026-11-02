# Call startup and job details review

The screen answers: what do I need to know about this job?

This is a single-section change within the existing Margaret Notebook direction. No new direction was drawn. The established MargaretTheme, shared page/header/actions, system type, adaptive surfaces and 24-point outer margins remain the design system.

The objects are one job, its explicitly linked customer, optional address, optional planned time, optional forecast, saved notes and a protected unfinished note. A contractor opens the screen on an iPhone to return to the job, call Margaret, edit a detail or add a note. Empty address/time values must offer their real edit actions. Real date formatting and server note dates are retained; no sample totals or metrics are introduced. Sample customers and addresses in screenshots are isolated test data.

Before: customer had its own filled block, address and planned time each repeated a microheading, and the call and note actions repeated explanatory sentences. The three details did not read as one object. The supplied TestFlight screenshot and the baseline simulator captures in `before/` show this state.

After: one flat adaptive section contains three individually tappable rows. Neutral symbols identify the customer, address and date; full descriptive labels remain available to VoiceOver. Empty values use actionable wording. Forecasts remain associated with the job's planned time and address. The call caption and routine note footer are removed; the unfinished-draft message remains actionable.

The first simulator review covered connecting, connected, muted/speaker-on, ended, denied-microphone, saved notes, empty notes, note-load error and editor states in light/dark and maximum Dynamic Type. The full-size icon column was too narrow at maximum text, so it now scales with the text. Speaker state is readable as “Speaker on”; its accessible label stays “Speaker” with an On/Off value.

The taste skill's DOM inspector cannot inspect SwiftUI. No DOM score or unsupported source-lint pass is claimed. Actual simulator screenshots and native interaction tests provide the visual evidence. Physical iPhone earpiece, loudspeaker and Bluetooth routing require device acceptance.

Final verification: all 108 native tests and four real iPhone 17e UI journeys passed. The final six-test regression/render pass produced 66 screenshots, all reviewed as six contact sheets after the icon-spacing correction. UI journeys cover note recovery, the address keyboard and Maps link at accessibility text size, pinned job calls, and saving/clearing planned times. Repository check passed 147 tests and 65 guard assertions; all 10 browser journeys passed. Native lint passed with no violations. The provider receipt records the actual time-of-day greeting and received nonzero audio energy.
