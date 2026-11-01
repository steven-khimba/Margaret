# Voice job review

Retained the app's existing neutral native design: shared header, page, labelled fields, feedback and bottom action. This is a confirmation sheet over the active call, with one primary Save job action. No keyboard is needed for the read-only speech summary; corrections can be requested by closing the review and speaking again.

Reviewed actual simulator sheet captures for review, saving and failed save in light/dark, regular and maximum accessibility text. The initial sheet did not inherit the test host's accessibility text setting. Passing the call's text size explicitly to the sheet corrected it. Final captures are indexed in index.json and contact.jpg; source is /tmp/margaret-voice-jobs-sheets-final.xcresult.

At maximum text, the fields and error require scrolling; the title, close control and Save job remain accessible. The lower error captures show the complete recovery text. Save progress overlays the existing label and keeps the bottom action in place. A lost save reply retains the proposal and operation for safe retry; a routine success banner is not inserted. The sheet uses a fixture transport, independently of the successful real OpenAI WebSocket and WebRTC audio tests recorded under artifacts/voice.
