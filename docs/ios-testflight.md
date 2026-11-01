# iOS TestFlight release

Current candidate: **0.1.0 (2)**, bundle **ie.margaret.app**, Apple team **Q7B779J9VA**.

**Not uploaded.** This candidate adds the warmer iOS flow and requires the authenticated Margaret service. The `margaret-api` Worker is now deployed with its EU D1 authentication database and signing secret, but email, social-provider credentials and the PostgreSQL/Hyperdrive business connection are still missing. See the [Cloudflare setup receipt](cloudflare-setup.md). `MARGARET_SERVICE_URL` remains blank until the complete service is verified. The public marketing site is not an authentication or workspace backend. The release build now rejects an empty or unsuitable service origin before compilation; this syntax check does not establish service readiness.

App Store Connect browser access is currently disabled in Work settings. The previous upload failed because no Apple app record existed for `ie.margaret.app`; its current status must be checked when access is available. No Apple processing, tester assignment or physical-device installation is claimed for build 2.

## Changes in build 2

- A quieter welcome, everyday form labels and a bottom “Add a job” action.
- Return to the last job opened in this account and business.
- Open a newly saved job immediately, with clear save feedback and native haptics.
- Keep unfinished enquiries and notes across relaunch, with Undo after clearing a note draft.
- Preserve note text when a save cannot be confirmed, and offer a way to check saved notes before retrying.
- Move sign-out and the current pilot limitations into Your account.

Local drafts use atomic file writes with iOS complete file protection, are excluded from backups, and are scoped by service, user and business. They remain on this device after sign-out and are only shown again after the same account authenticates into the same business. Saved jobs and notes come from the authenticated backend. Draft persistence is not cloud backup or offline submission; the app reports local storage failures without claiming the draft is safely on disk.

## Release prerequisites

1. Provision the private application Worker with D1 authentication, Cloudflare Email delivery, provider credentials and the Postgres/Hyperdrive business database described in [authentication setup](authentication.md). Verify real sign-in, business creation and tenant isolation at the HTTPS application origin.
2. Enable App Store Connect browser access and verify/create the app record: iOS, `ie.margaret.app`, English (UK), SKU `margaret-ios`, requested name Margaret. Check available build numbers before archiving.
3. Run the checks below, archive with the verified application origin and inspect the signed archive. Never use the marketing hostname or loopback service for TestFlight.
4. Upload, wait for Apple processing, save the [beta notes](release-notes/0.1.0-2.md), assign the build to the intended internal tester group, and verify its Testing status. Group assignment is not proof of physical-device installation.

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
