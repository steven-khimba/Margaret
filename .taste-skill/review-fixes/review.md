# Review fixes — build 6

The light-mode simulator suite passed all 13 unit tests and five UI journeys. Screenshot attachments are in `light/`; `light/review-contact-sheet.jpg` shows the changed note states and current welcome.

Reviewed the pending save after reopening a job, the retained new draft after delayed completion, uncertain-save feedback, and maximum accessibility text. Pending state remains visible and disables duplicate submission. Completion restores the normal Save note action without deleting the newer draft. Saved notes and draft remain separate. Controls and feedback retain the shared typography, spacing and colours. Large text flows vertically without truncating note content; the screen scrolls.

The UI test also terminates and relaunches the application to verify retained draft persistence. Fixture calls hold the note response after the server commits, reproducing an actual late completion rather than only a slow request before commit.

These are simulator and fixture-provider checks, not physical-device or live provider verification.

The delayed-save regression also passed in dark mode. Pending and completed-save screenshots were reviewed in `dark/`: text and action contrast remain clear, and the newer draft survives completion and restart.
