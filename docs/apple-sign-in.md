# Apple sign-in configuration — 1 November 2026

The reported `PROVIDER_NOT_FOUND` failure came from the deployed backend having no Apple provider credentials. The iPhone screenshots show that response in the authentication browser and a separate `WebAuthenticationSession` error.

With the user's explicit approval, the existing Apple Developer session was used to enable Sign in with Apple for Margaret and register dedicated credentials. No unrelated application's credentials were reused.

| Setting                            | Registered value                                                     |
| ---------------------------------- | -------------------------------------------------------------------- |
| Apple team                         | `Q7B779J9VA`                                                         |
| Primary App ID                     | `ie.margaret.app`                                                    |
| Services ID / OAuth client ID      | `ie.margaret.app.auth`                                               |
| Services ID description            | `Margaret Sign In`                                                   |
| Signing key name / ID              | `Margaret Sign In` / `LGDA5YQJ4W`                                    |
| Domain                             | `margaret-api.stevenkearney.workers.dev`                             |
| Callback                           | `https://margaret-api.stevenkearney.workers.dev/auth/callback/apple` |
| Worker secret names                | `APPLE_CLIENT_ID`, `APPLE_CLIENT_SECRET`                             |
| Worker version after secret change | `b6b47c8d-9453-4c73-95c9-2e52fa086b2c`                               |

The Worker deployment changed its secrets only. Its existing code, assets, D1 bindings and private business objects were retained. No new TestFlight binary was uploaded for this fix.

## Native iOS implementation

The working tree now starts Apple sign-in through `ASAuthorizationAppleIDProvider` and `ASAuthorizationController`, replacing the shared `ASWebAuthenticationSession` path for Apple only. The native request uses random state and a SHA-256 nonce. Returned state is checked before the identity token and original nonce are sent to Better Auth's existing `/auth/sign-in/social` endpoint. Better Auth's built-in verification checks Apple's RS256 signature, issuer, time claims, nonce and the configured web/native audiences; no client-supplied identity is trusted without that verification. Account linking by email remains disabled.

`Margaret.entitlements` enables `com.apple.developer.applesignin`, and `project.yml` includes it for signing. The backend accepts both the Services ID `ie.margaret.app.auth` and bundle ID `ie.margaret.app`. The existing web OAuth flow remains supported. User cancellation is quiet, and a late credential after sign-out is discarded before backend exchange.

The backend audience update is deployed as Worker version `200de03f-4020-4560-a9ec-43b5aca9bfec`. Apple accepted the new signed iOS build **0.1.0 (7)** at **19:46:16 UTC on 1 November 2026**; the archive and its refreshed provisioning profile both contain the native Apple entitlement. Apple completed processing; build 7 is **Testing** in **Margaret Internal** with its existing one tester, and the testing notes are saved. Local/mocked verification does not establish successful native authorization on the physical device. The registration and earlier deployment receipts below describe the original web-provider setup.

Local verification of the native change: `npm run check` passed 81 tests and 65 guard assertions; seven browser journeys passed. All 18 native unit tests passed, including native request state/nonce binding, direct session exchange, cancellation and stale credentials after sign-out. Simulator UI tests verified Apple's own account-required prompt directly over Margaret and recovery after dismissal, plus existing email navigation, in light and dark. The simulator has no Apple account, so these checks do not establish successful Apple credential issuance or a live login. Screenshots and verification notes are in `.taste-skill/native-apple/`.

## Credentials and renewal

The private key is retained in the ignored local file `.data/apple-sign-in/AuthKey_LGDA5YQJ4W.p8`, with mode `0600` inside a `0700` directory. Keep a secure backup: Apple permits only one download. The private key and generated client-secret value are absent from the committed evidence and browser assets.

The installed client-secret JWT was generated with ES256, key ID `LGDA5YQJ4W`, issuer `Q7B779J9VA`, subject `ie.margaret.app.auth`, and audience `https://appleid.apple.com`. Its signature and claims were verified locally before installation. It expires on **30 April 2027 at 18:39:13 UTC**.

Before that expiry, generate a new JWT from the protected key with those same identifiers, an issued-at timestamp and an expiry no more than 180 days later. Verify its signature and claims, then pipe the value directly to `wrangler secret put APPLE_CLIENT_SECRET` from `apps/api`. Do not print it, put it in shell history, or commit it. Record the replacement expiry and recheck live login. This deployment uses a static JWT; automatic renewal is not configured. See [Better Auth's Apple configuration](https://better-auth.com/docs/authentication/apple) and [Apple's key setup](https://developer.apple.com/help/account/capabilities/create-a-sign-in-with-apple-private-key/).

Apple warned that enabling the App ID capability invalidates provisioning profiles for future builds. Regenerate profiles for the next iOS archive; this backend configuration change does not modify the installed TestFlight binary.

## Verification and limits

- Local: `npm run check` passed with 77 tests and 65 guard assertions. All five `npm run test:e2e` journeys passed with isolated test authentication. Audit reported zero vulnerabilities; the API Worker dry run passed.
- Live backend: native Apple start changed from 404 / `PROVIDER_NOT_FOUND` to 302 targeting `appleid.apple.com`, with the registered client ID, exact callback, `form_post`, OAuth state, a Secure state cookie and `Cache-Control: no-store`.
- Live browser: Apple rendered “Use your Apple Account to sign in to ‘Margaret Sign In’.” No invalid-client or invalid-redirect error appeared. The browser requires the user's Apple credentials to continue; code exchange, account creation and the return to the native app were not exercised.
- Live service: `/health` and the app page returned 200; anonymous `/api/jobs` returned 401/no-store. TLS verification remained enabled.
- Separate marketing site: rendered normally, calculator returned €450.00 for three days at €150, and `/api/jobs` remained denied with 503/no-store.
- Physical device: successful TestFlight sign-in remains pending the user's retry. Local tests and the Apple login page do not prove completion on the iPhone.

Non-secret metadata is in `artifacts/auth/apple-sign-in-setup.json`. Browser evidence is in `artifacts/auth/apple-signing-key-created.jpg`, `artifacts/auth/apple-web-auth-registered.jpg` and `artifacts/auth/apple-live-sign-in.jpg`.
