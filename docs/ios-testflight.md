# iOS TestFlight release

Current candidate: **0.1.0 (2)**, bundle **ie.margaret.app**, Apple team **Q7B779J9VA**.

**Distributed to `stevenkearney@gmail.com`; invitation received in Gmail.** Apple accepted build 0.1.0 (2) at 16:35 UTC on 1 November 2026. The signed archive embeds `https://margaret-api.stevenkearney.workers.dev`; signature, bundle ID, version/build, icon and privacy manifest were verified. The source is commit `c30cc34aab6fe65d39c79ea4bbce863303549c36`, whose GitHub web/API, browser and native checks all passed.

The Apple listing is **Margaret: Jobs & Notes**, app ID **6829481757**, SKU `margaret-ios`, English (UK), with limited user access. Apple rejected the bare name Margaret because another app already uses it; the on-device display name is still Margaret. [Open TestFlight](https://appstoreconnect.apple.com/teams/4ab1d8e0-03b2-4974-9e79-8ff2b317eab8/apps/6829481757/testflight/ios). Upload evidence is saved in `artifacts/releases/testflight-build-2.json`, `testflight-build-2-processing.jpg` and `testflight-build-2-notes-saved.jpg`. Margaret Internal contains 1 tester and 1 build, with automatic distribution disabled. On 1 November 2026, the user approved adding Margaret to the existing Gmail account’s Developer/Customer Support app access. Apple shows `stevenkearney@gmail.com` as Invited; the TestFlight invitation arrived in its Gmail inbox at 17:06:20 UTC. The group build row still reports Ready to Test. Evidence: `testflight-build-2-invited.jpg` and `testflight-build-2-distributed.jpg`. Installation and tester acceptance have not been verified.

The application backend is **not ready for use**: successful live sign-in/workspace verification and social-provider credentials remain pending. Live email delivery has been verified. The Cloudflare-only business backend is deployed; anonymous API requests now correctly return 401. See the [Cloudflare setup receipt](cloudflare-setup.md). The project default `MARGARET_SERVICE_URL` remains blank; this archive supplied the deployed application origin explicitly. The release URL guard checks syntax, not service readiness. The invitation does not establish successful physical-device installation or live workspace access.

Browser access now works. The in-app browser has a valid Apple session; Chrome's Apple sign-in stalled. Cloudflare account sign-in is available. The uploaded build is available through the internal tester invitation; backend verification remains incomplete.

## Changes in build 2

- A quieter welcome, everyday form labels and a bottom “Add a job” action.
- Return to the last job opened in this account and business.
- Open a newly saved job immediately, with clear save feedback and native haptics.
- Keep unfinished enquiries and notes across relaunch, with Undo after clearing a note draft.
- Preserve note text when a save cannot be confirmed, and offer a way to check saved notes before retrying.
- Move sign-out and the current pilot limitations into Your account.

Local drafts use atomic file writes with iOS complete file protection, are excluded from backups, and are scoped by service, user and business. They remain on this device after sign-out and are only shown again after the same account authenticates into the same business. Saved jobs and notes come from the authenticated backend. Draft persistence is not cloud backup or offline submission; the app reports local storage failures without claiming the draft is safely on disk.

## Release prerequisites

1. Provision the private application Worker with D1 authentication, Cloudflare Email delivery, provider credentials, the D1 business directory and private SQLite Durable Objects described in [authentication setup](authentication.md). Verify real sign-in, business creation and tenant isolation at the HTTPS application origin.
2. Completed: app record created, candidate archived and signed, and build 2 uploaded for internal testing only. Do not upload build number 2 again after successful acceptance.
3. Completed: Apple marked the build Ready to Test and the [beta notes](release-notes/0.1.0-2.md) were saved, with the backend limitation explicit.
4. Completed: build 2 is assigned to Margaret Internal and the requested Gmail tester is Invited, with inbox receipt verified. The group build row reports Ready to Test; physical-device installation and live sign-in remain unverified.

## Verification and release commands

```sh
npm run check
npm run test:e2e
npm audit --audit-level=moderate
npm exec -w @margaret/api -- wrangler deploy --dry-run
xcodegen generate --spec apps/ios/project.yml
```

For simulator UI tests, start `node --import tsx tests/e2e/server.ts` on port 8799. Keep simulator signing enabled for Keychain access. Run the `AuthSessionTests`, `WorkspaceMemoryTests` and `MargaretUITests` targets; the older standalone `PilotRepositoryTests` file-protection assertion has a separate known simulator limitation. The test inbox and simulated note failure are outside the production application graph. The `-collect-test-diagnostics never` option avoids lengthy optional simulator diagnostic collection; test results and screenshot attachments are still saved.

Once a live origin is verified, set `MARGARET_SERVICE_URL` to that origin in the archive command:

```sh
xcodebuild -project apps/ios/Margaret.xcodeproj -scheme Margaret \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath apps/ios/.build/releases/Margaret-0.1.0-2.xcarchive \
  MARGARET_SERVICE_URL="$MARGARET_SERVICE_URL" \
  -allowProvisioningUpdates archive

xcodebuild -exportArchive \
  -archivePath apps/ios/.build/releases/Margaret-0.1.0-2.xcarchive \
  -exportPath apps/ios/.build/releases/upload-2 \
  -exportOptionsPlist apps/ios/ExportOptions-TestFlight.plist \
  -allowProvisioningUpdates
```

The export command uploads to Apple. Before running it, verify bundle ID, version/build, embedded HTTPS service origin, signature, icon and privacy manifest. A successful upload must still be followed by processing and tester-group verification.

## Historical build 1

Build 0.1.0 (1) was a standalone on-device pilot predating mandatory authentication. Its signed archive and IPA remain under `apps/ios/.build/releases/`, with a local `release-receipt.json`. It was not uploaded because the matching App Store Connect app record was missing. Those artifacts do not contain the current authentication or friendly-flow changes and must not be substituted for build 2.
