# Quiet saves and stable progress

## Before

The supplied device capture shows a green “Job saved. Add a note whenever you’re ready.” row above the composer. Job details also inserted a loading row and arriving saved notes above that composer. Note success and draft-cleared feedback appeared above the Save note action. These transient rows changed the position of controls the person was using.

## Change

Routine job/note success text and the draft-cleared message are removed. Saved content and the existing success haptic confirm saves. Clear draft becomes Undo in a reserved utility row below the Save note button. Actionable error and retry feedback remains below those controls.

Saved notes follow the composer. Header progress lives in a permanent 24-point slot; only its indicator enters the accessibility tree. Action labels keep the resting text for measurement and overlay progress without changing button size. Home, email/business setup and provider sign-in no longer insert loading rows.

## Simulator review

The final light suite passed 18 native unit tests and six UI journeys on iPhone 17e. Named captures and contact sheets are in `light/`, indexed by test and state in `light/index.json`. Reviewed welcome/native Apple presentation, email/code flow, business setup and selection, empty/populated home, enquiry sheets, job details, note keyboard, disabled actions, uncertain save, Clear draft/Undo, saved content, account sheet and relaunch. The maximum accessibility text journey passed; forms scroll and actions grow rather than reducing text size. Saved notes can sit below the fold, intentionally after the editor.

The held-request regression compares the actual editor and Save note CGRects before/during saving, before/after loading existing notes, and after a delayed save completes. All comparisons pass in light mode, while the newer draft survives navigation and relaunch. Captures “Pending save after reopening job”, “Loaded notes leave editor in place” and “New writing survives delayed save” show these states side by side. An initial run found a hidden accessibility element left on the reserved slot; the fix puts accessibility metadata on the conditional indicator, and the full light suite passed again.

The separate dark suite passed all three journeys on iPhone 18 Pro Max: ordinary draft/save/recovery, maximum accessibility text, and the held loading/save regression with the same exact frame comparisons. Reviewed the corresponding welcome, email, business setup, home, enquiry sheet/keyboard, job editor, spinner, disabled/error, Undo and saved-note captures in `dark/`, indexed in `dark/index.json`. Light/dark surfaces and text remain legible, navigation stays neutral, and neither progress indicator changes the surrounding layout. No further visual changes were needed.

No physical-device layout result is claimed. The simulator uses local fixture accounts and data; native Apple credential completion is not exercised because the simulator has no Apple account. Browser DOM inspection does not support SwiftUI and is not claimed as native visual evidence.
