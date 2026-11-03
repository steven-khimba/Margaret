# Documents in Jobs options

Moved the Home Documents action into Jobs → ⋯ → Documents, between New job and Archived jobs. It opens the existing Documents screen and clears search focus. Crew visibility is unchanged. The standalone Home button is removed.

`npm run check` passed locally: 258 tests, 63 files, and 71 guard assertions. `npm run test:e2e` passed all 17 journeys. Native lint and source policy passed. The existing Home visual matrix passed in light/dark and maximum accessibility text, including loading, empty, error and crew states.

The existing document journeys now return from the job screen to Home, open Documents through Jobs options, and explicitly choose the job for a new document. Both journeys passed, including regular-text draft validation and the dark accessibility invoice save, lost-reply retry and actual PDF preview. Reviewed menu and destination screenshots in both variants. An initial run was stopped to update the test helper: its preceding setup leaves the app on a job, so the Home-menu journey must first return to Home. No production workaround was needed.

Reviewed the small navigation diff; no actionable findings. Preserved the separate offline and model-upgrade changes in the main checkout. No deployment or TestFlight upload.
