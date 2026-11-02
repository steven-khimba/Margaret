# Native Apple sign-in

The previous iOS implementation sent Apple, Google and Microsoft through `ASWebAuthenticationSession`. That explains the browser behind Apple's consent sheet in the supplied photo.

Apple now uses `ASAuthorizationAppleIDProvider` and `ASAuthorizationController` directly. Its request carries random state and a SHA-256 nonce. The app checks returned state, then submits the identity token and original nonce to Better Auth's existing sign-in endpoint. The server verifies Apple's signature, issuer, time claims, native/web audiences and nonce before issuing a Margaret bearer session. Google and Microsoft keep their existing browser/PKCE flows.

The app's Sign in with Apple entitlement is included in both build configurations. The generated simulator entitlement file also contains it. A future signed device build needs a refreshed profile containing that capability.

## Evidence

- `npm run check`: 81 tests and 65 guard assertions passed, alongside lint, formatting, types, contracts, architecture, builds and public-artifact checks. SwiftLint and `git diff --check` passed.
- Seven browser journeys passed with local fixtures. The two native-Apple API tests use generated RSA signing keys and a mocked Apple key endpoint, while retaining real Better Auth verification. They accept the exact native and web audiences and reject wrong audience, issuer, nonce, missing nonce claim, expiry, forged signature and malformed tokens without creating accounts/sessions. Each test request has a distinct fixture IP so production rate limiting stays enabled.
- All 18 native unit tests passed, including five new Apple tests covering the request's state/hashed nonce, invalid credential boundaries, direct token/session exchange, cancellation and stale credentials after sign-out.
- iPhone 18 Pro Max dark and iPhone 17e light UI journeys passed. Apple's own account-required alert appears directly over Margaret; the test verifies the native system prompt, absence of app web views, and usable sign-in controls after dismissal. Existing portrait/landscape welcome and email navigation also passed. Screenshots are in `dark/` and `light/`.
- The native prompt/dismissal journey also passed at maximum accessibility text on iPhone 18 Pro Max. Both screenshots were reviewed in `large/review.jpg`; Apple's prompt grows vertically and both actions remain visible. The app remains scrollable for long feedback.
- The first UI run caught an executor assertion in the new default Apple callback. Explicit `@MainActor` isolation fixed it; subsequent tests execute the production callback rather than an injected mock. The test was separated into `AppleSignInUITests.swift` to respect the existing type-size limit. A subsequent selector was corrected for Apple's nonbreaking space in its system alert title.

## Limits

The simulators have no Apple account. The observed prompt is Apple's native request to sign in through Settings; it does not establish successful credential issuance, Face ID, or a completed Apple/Margaret login. Dismissing the missing-account prompt produces ordinary failure feedback and restores the buttons. Explicit user-cancellation handling is verified separately by unit test.

Release update: the backend audience configuration is deployed as Worker version `200de03f-4020-4560-a9ec-43b5aca9bfec`, and Apple accepted signed build 0.1.0 (7). App Store Connect now shows build 7 Testing in Margaret Internal with one tester and saved testing notes. The new build must be installed from TestFlight before device verification. Successful real-device Apple sign-in remains unverified. No credentials were changed or printed.
