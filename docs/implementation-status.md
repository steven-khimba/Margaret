# Implementation status

This older milestone inventory predates mandatory authentication and the Cloudflare-only storage decision. For current identity, storage and iOS release state use [authentication](authentication.md), [Cloudflare setup](cloudflare-setup.md) and [TestFlight](ios-testflight.md). The remaining product milestones below are not completed by infrastructure setup.

| Area        | Implemented                                                                                                                                    | Remaining                                                                                                    |
| ----------- | ---------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| Backend     | Hono, Postgres interface, persistent PGlite local runtime, Worker entrypoint                                                                   | Provisioned EU environment and operational controls                                                          |
| Identity    | Auth0 JWT verification, SPA sign-in, membership lookup, business creation                                                                      | BFF cookies, native PKCE, invitations, ownership transfer and member management                              |
| Isolation   | Explicit business predicates, forced RLS, crew restrictions, non-owner RLS test                                                                | Live Cloudflare business isolation verification and wider adversarial tests                                  |
| Jobs        | Enquiries, customer/site details, notes, stage transitions                                                                                     | Appointments, crew assignment controls, photographs and variations                                           |
| Quotes      | Integer calculations, versions, payload hashes, approval expiry, supersession checks, secure links, explicit acceptance                        | PDFs, Gmail delivery, resend/reconciliation, stronger identity evidence where needed                         |
| AI          | Optional Responses conversation with scoped confirmed memory and recent-job context, operation deduplication, task cap                         | Live provider quality evaluation, autonomous action loop and measured business-outcome learning              |
| Voice       | Unreleased native call/review flow; restricted test key; real WebSocket/WebRTC audio created isolated sample jobs; production calling disabled | Hardware acceptance, production activation, commercial approvals, transcripts and measured billing           |
| Memory      | Scoped owner-confirmed and learned preferences, review/correction/forgetting, durable extraction, separate customer IDs                        | Live extractor evaluation and hardware/provider transcript acceptance; see [self-learning](self-learning.md) |
| Google      | Read-only OAuth pilot, PKCE/state, encrypted tokens, refresh, metadata listing and idempotent manual enquiry import; mocked tests only         | Live account connection, mailbox history, Pub/Sub, Calendar, verification and approved sending               |
| Xero        | HTTP invoice adapter only; issue endpoint fails closed                                                                                         | OAuth, contact/tax mapping, approved issuance, documents, webhooks, payments and reminders                   |
| Reliability | Transactional quote operations, approval replay safety, outbox schema                                                                          | Outbox dispatcher, provider actions, reconciliation and failure recovery                                     |
| Billing     | Subscription/usage schemas and text-task cap                                                                                                   | RevenueCat, Stripe, StoreKit, Play Billing, entitlements and voice allowances                                |
| Web         | Responsive Today, jobs/notebook, quotes, approvals, memory, settings, export                                                                   | Scheduling, team administration, billing and complete connected workflows                                    |
| Marketing   | Astro site, working sample calculator, accurate development disclosures                                                                        | Production URLs, policies, pilot signup and approved prices                                                  |
| iOS         | SwiftUI jobs, new enquiry, written notes; simulator compilation verified                                                                       | Voice, offline files, Auth0, approvals, notifications, billing and device testing                            |
| Android     | Compose jobs, new enquiry and written notes foundation                                                                                         | Compilation verification, Gradle wrapper, voice, offline files, auth and billing                             |
| Privacy     | Private API access, export, manual memory deletion, origin checks, credential encryption helper                                                | Workspace/account deletion, retention workers, storage scanning and key rotation                             |

## Current pilot decision

The user confirmed a personal Gmail test mailbox (configured only in the untracked local `.env`) and deferred Xero. Invoicing remains disabled. Follow [Google setup](google-setup.md) to configure the OAuth app and complete account consent.

## Next delivery order

1. Complete Google OAuth and sync in a staging mailbox; add calendar availability and durable scheduling.
2. Finish the transactional action dispatcher and provider reconciliation, including ambiguous sends.
3. Add quote PDFs and approved Gmail delivery. Resume Xero only when the pilot scope includes it.
4. Implement live voice using an EU Durable Object sideband, transcript assembly and bounded tool execution.
5. Add native auth, job approvals, offline notes/photos and notifications; verify physical devices.
6. Implement memory consolidation and evaluations, team administration and standing-rule shadow mode.
7. Finish subscriptions, retention/deletion, provider verification, operational exercises and the pilot.

## External prerequisites

No provider credentials were present in the implementation environment. Apple, Google and Microsoft sign-in registrations, Google OAuth/Pub/Sub, Xero developer app/test organisation, OpenAI project access, Cloudflare resources, Apple/Google developer accounts, RevenueCat and Stripe must be supplied or provisioned before their live integrations can be verified. Never paste secrets into tracked files.
