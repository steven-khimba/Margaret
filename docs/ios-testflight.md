# iOS TestFlight release

Current source now requires [Cloudflare-backed sign-in](authentication.md). The archives and release evidence below predate that change and retain the standalone pilot behavior. A new configured archive and provider/device verification are required before distributing the authentication build.

Candidate: **0.1.0 (1)**, bundle **ie.margaret.app**, Apple team **Q7B779J9VA**.

Status: **not uploaded**. The upload stopped because no App Store Connect record exists for `ie.margaret.app`. The Mac is locked and browser access is disabled, so app-record creation could not be completed.

The current native UI was rebuilt into a signed Release archive at `apps/ios/.build/releases/Margaret-0.1.0-1.xcarchive`. The matching App Store IPA is `apps/ios/.build/releases/Margaret-0.1.0-1.ipa`; its SHA-256 and source hashes are recorded in the local `release-receipt.json`. Identity, signature, icon, privacy manifest and absence of the localhost client were verified. The initial archive is retained separately; use the current archive for a retry. All current iOS simulator test targets compile with `build-for-testing`.

Passed: repository check (52 tests), browser tests (2), npm audit (zero vulnerabilities), Worker dry run, and a macOS repository smoke test covering persistence, concurrent writes and corrupt-record preservation. iOS test targets compiled, but simulator execution did not complete and was cancelled. A new simulator boot and a later archive attempt failed with insufficient disk space (under 200 MB available). The incomplete simulator result bundle from this attempt was removed; broader cache cleanup is awaiting approval. No Apple processing, tester assignment, physical-device test or installation is verified.

The required app record should use the registered bundle ID `ie.margaret.app`, platform iOS, primary language English (UK), and SKU `margaret-ios`. Requested app name: Margaret (availability not yet checked). No tester access or account permissions have been changed.

## Pilot scope

The candidate is a standalone on-device pilot. It creates enquiries, lists jobs and saves written notes across launches. Its actor-backed repository serializes writes, uses atomic replacement with iOS complete file protection, validates fields and preserves unreadable or unsupported records rather than resetting them. Data belongs to this app installation; there is no Margaret cloud sync or web-workspace connection.

The Release build excludes the debug localhost client. It does not provide sign-in, live voice, Gmail, billing, invoices, native quote approvals, or team sharing. Debug builds can explicitly use the local development server with `MARGARET_USE_LOCAL_API=1` in the Xcode scheme's launch environment. Release uses the on-device repository regardless of that environment variable.

The app includes an opaque 1024px icon, privacy manifest, supported iPad orientations, explicit marketing/build versions and an encryption declaration. No microphone access is requested. The upload configuration restricts this foundation candidate to internal TestFlight testing.

## What to Test

This is Margaret's first on-device pilot for contractor enquiries and written site notes.

1. Create an enquiry with a customer, work requested and site address.
2. Open the job and save a written site note.
3. Close and reopen Margaret. Confirm that the enquiry and note remain.
4. Try empty fields and longer notes; report unclear messages or layout problems.

Jobs and notes are stored in this app installation. There is no Margaret cloud backup or sync, and deleting the app removes its local records. Voice, Gmail, quote approvals, invoicing and billing are not connected. Use sample records for this pilot.

## Release commands

From `apps/ios`, run `xcodegen generate`. From the repository root:

```sh
npm run check
npm run test:e2e
npm audit --audit-level=moderate
npm run dry-run -w @margaret/api
xcodebuild -project apps/ios/Margaret.xcodeproj -scheme Margaret -destination 'platform=iOS Simulator,id=<available-simulator-id>' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test
xcodebuild -project apps/ios/Margaret.xcodeproj -scheme Margaret -configuration Release -destination 'generic/platform=iOS' -archivePath apps/ios/.build/releases/Margaret-0.1.0-1.xcarchive -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath apps/ios/.build/releases/Margaret-0.1.0-1.xcarchive -exportPath apps/ios/.build/releases/upload -exportOptionsPlist apps/ios/ExportOptions-TestFlight.plist -allowProvisioningUpdates
```

Before upload, verify the signed archive's identity/version, icon, privacy manifest and absence of localhost credentials/client code. The last command uploads to Apple. App Store Connect needs a matching app record before the first upload. After processing, verify the build in the intended internal tester group and save the beta notes. An upload receipt does not prove that testers can install it, and simulator tests do not prove physical-device behavior.
