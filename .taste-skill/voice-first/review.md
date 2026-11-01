# Voice first entry and native call screen

## Inventory and decision

- The product is Margaret, the contractor's practical admin partner, used on an iPhone.
- Home shows real jobs, a recent job and an optional written draft; new accounts start empty.
- The main task is starting a conversation. Opening work and adding written details remain available.
- The home question is “How do I speak to Margaret or return to my work?”
- The call question is “Is Margaret connected, and can I mute or end the call?”
- Call phases come from the transport and server, with no invented connected state in the production app.
- The existing neutral SwiftUI theme, wordmark, margins and shared buttons remain the design direction.
- The existing direction is retained for this component change; no new palette, font or decorative treatment is introduced.

## Before and changes

`before-home-light.png` is the prior simulator home from build 8. Written entry was the primary action and there was no calling entry point. The new home pins Call Margaret as the primary action; written entry is secondary and existing job navigation survives.

The call screen uses the same header, page, feedback and bottom action. End call stays at the bottom. Mute and speaker are secondary controls; speaker has a selected glyph and accessible On/Off value. Connection text has a reserved measuring area, so its updates do not move controls. Errors follow the controls. No waveform, invented transcript or decorative orb is shown.

## Look and fix

The first simulator-host accessibility capture exposed narrow audio controls with letter-by-letter wrapping. The corrected screen stacks those controls vertically at accessibility sizes, uses a compact status and short AI disclosure, and reserves the maximum status height. Normal-size controls remain side by side. These are actual SwiftUI renders in the simulator host with a fixture transport, not evidence of a connected OpenAI call.

The final review covers the 16 simulator-host call-state captures in `light/`, plus the real app's home/unavailable/return flow in light and dark. Screenshots and contact sheets are indexed in `light/index.json` and `dark/index.json`. Call Margaret is visible above the fold in both normal and maximum text. The corrected audio controls fit, status changes retain their space, and End call stays accessible at the bottom. At maximum text, supporting paragraphs can require scrolling; text is not reduced or clipped to force them above the fold.

All 25 native unit tests passed. Six light UI journeys and the separate dark maximum-text journey passed, including job entry sheets, note keyboard, disabled/error states, draft recovery, delayed saves and navigation. The UI fixture reports voice unavailable, so the actual app exercises that state without opening the microphone. The connected-state images use a fixture media transport; they do not prove an OpenAI connection. OpenAI key creation was cancelled at the user's request; live audio, hardware routes and TestFlight distribution are not verified for this change. SwiftUI has no browser DOM inspection pass.

## Later job-creation verification

The user subsequently authorised key creation and isolated voice tests. Real OpenAI WebSocket and WebRTC audio successfully prepared and saved sample jobs. The job review sheet and retry states were added and reviewed in [job-review/review.md](job-review/review.md). Current evidence is in `artifacts/voice/live-job-verification.json`; the earlier key cancellation and fixture-only results above describe the initial run. No voice build has been distributed.
