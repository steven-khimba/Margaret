# Margaret voice orb

The call page answers “Is my call connected, and how do I control it?” A native procedural sphere is the primary visual, with the actual connection/mute status directly below it. Mute and Speaker have neutral outlined controls; End call/Done remains the single primary bottom action. Job calls retain their immutable customer/job label.

Reference: https://ui.elevenlabs.io/docs/components/orb. This implementation uses SwiftUI Canvas and TimelineView rather than the web component or another provider SDK. It is an original sphere of flowing filaments using MargaretTheme ink and the confirmed-connection accent. The surrounding surfaces and controls remain flat. Style: true-black-flat, seed 1025997951, existing palette and system type retained; no redraws. The orb is the main call-state visualisation, so its colour area exceeds the ordinary chrome budget.

Motion follows call state, not measured speech volume. It runs at a maximum requested cadence of 30 fps while the call is connecting/connected, visible and active. It freezes when muted, ended, covered by permissions/job review, backgrounded or Reduce Motion is enabled. A renderer test compares frames to prove active motion and identical paused/Reduce Motion output. The operating-system Reduce Motion preference is read by CallView and passed explicitly to the renderer; the read-only system environment value is not overridden in tests.

Actual simulator screenshots cover light/dark, regular/maximum accessibility text, connecting/connected/muted/ended, microphone denial and setup recovery, and job review/saving/error sheets. Large content is scrollable; lower captures show controls and recovery actions. The native UI journeys exercise direct calling, cancellation, permission setup, pinned job/customer context and preservation of an unfinished note.

Verification is local and uses fixture providers. Physical iPhone audio and a new TestFlight release have not been performed for this visual change. No browser DOM inspection result is claimed for SwiftUI. Source guards were retained without exceptions.
