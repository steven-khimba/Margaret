# Customer-isolated learning

Learning is opt-in per business and restricted to authenticated owner input. Automatic candidates use a finite vocabulary for tone, detail, presentation, contact-time preferences and planning habits. Other suggestions require review. Money, tax, contractual permission and action approval remain outside learning authority.

## Identity and context

Customers have stable IDs. Identical names, addresses and shared contact details never merge records. Version 2 migrates each existing job to a separate customer. Existing unscoped memories retain their content but enter scope review; they are excluded from all model requests until the owner confirms their business-wide scope or recreates them for a specific customer. New enquiries can select an existing customer or create a separate record; Gmail imports remain separate until explicitly linked.

Every memory, conversation, learning source and draft has a business, customer or job scope. SQL filters identity before relevance ranking. Business-only conversations receive no recent customer jobs, notes or customer memories. Customer tasks receive business preferences and the selected customer's records; job tasks add only that job's details. Context-free mention of a name is not authority to retrieve a customer.

Linking a job to another customer increments its context version, retires the old scope, cancels pending extraction and moves prior job memories into the original customer's review queue. They remain inactive until the owner explicitly confirms their wider customer scope. New clients also pin note writes and saved draft wording to the customer and context version that were displayed; a late save after relinking is rejected. The relink action warns before clearing the current unsaved note. Notes retain their original customer and job-context version and do not appear in a relinked context. Relinking is rejected once any quote exists, preserving commercial documents and public quote identity. Old conversations remain historical records of their original scope and cannot continue under the new customer. Responses, drafts and retries validate their context generation and memory versions before returning cached content.

## Activation and evidence

An explicit preference needs one exact owner excerpt. Inference needs three distinct conversations, calls or jobs in the same scope. Repeated turns and quote edits within one source group count once. An explicit correction may supersede an inferred preference; confirmed conflicts require review. Customer messages, imports, quoted instructions and assistant replies are excluded as independent evidence by the extraction contract.

The bounded structured-output extractor proposes candidates. Deterministic code checks allowed categories/values, exact evidence, identity, independent evidence counts, suppression and conflicts. This limits activation; it does not make model interpretation infallible. Provider-backed evaluation is a release gate.

## Processing and controls

Successful source writes enqueue durable jobs. One job is processed per worker tick with a one-minute lease and at most three provider attempts. Each attempt counts toward a separate 100-attempt monthly business allowance, configurable through `LEARNING_TASK_CAP`. Missing keys and exhausted allowance preserve queued work. Pausing invalidates pending and in-flight work; resuming learns from new sources only.

Owners can inspect, correct, confirm, reject or forget memories and inspect retained supporting sources. Conversations and transcripts remain until explicitly deleted. Deletion keeps memories by default; the optional removal applies to automatic memories, preserving manually confirmed memories. Forgetting clears the memory and evidence and stores a content-free hash suppression so old queued evidence cannot recreate it. Explicit manual instructions may establish a preference again.

Text and draft operations require idempotency keys, count toward the existing AI task allowance, and never execute business actions. Drafts remain editable suggestions; saving one as a note is explicit and excluded from learning to prevent feedback loops.

## Voice

The private business Durable Object attaches a server-authenticated provider sideband before returning the SDP answer. Only provider transcript events enter learning. Caller and assistant fragments retain event identity and timing; reflected audio is discarded. The application cannot cryptographically identify who spoke into an owner's microphone; owners must review unexpected memories.

Learning waits for a confirmed `session.closed` event. Missing attachment, broken coverage, oversized transcripts or uncertain finalisation leave the call incomplete and prevent activation. Changing customers requires a separate call. Existing bounded voice job preparation and explicit native confirmation are preserved.

Call cleanup and learning share an earliest-deadline scheduler. Call expiry and ambiguous hangup reconciliation run before extraction. Long model requests do not hold business transactions.

## Configuration and release gates

- `ENABLE_ASSISTANT=true` enables text responses and drafts in the private production workspace; the server-only `OPENAI_API_KEY` is required.
- `ENABLE_LEARNING=true` enables extraction. Default activation is shadow mode: suggestions stay in review.
- `LEARNING_MODE=automatic` permits eligible automatic activation after evaluation passes. Business opt-in remains required in both modes.
- `ENABLE_LIVE=true` separately enables voice. None of these flags belongs on the public marketing Worker.

Do not enable automatic activation until the versioned evaluation set has zero customer leaks, zero consequential-rule auto-activations and at least 95% eligible-preference precision with the configured model. Local fixtures do not establish these model-quality measurements. Live provider access and physical iPhone voice/transcript checks remain separate acceptance evidence.

## Local verification receipt

The implementation passed `npm run check` with 104 tests and 65 architecture guard assertions, eight Chrome journeys, native lint, 22 selected native unit/visual tests and authenticated native UI journeys for job/note persistence and memory review. Same-name customer tests inspect the actual outbound model request body using a provider fixture. Populated SQLite upgrade tests quarantine legacy memories and preserve separate customer identities. Worker dry-run bundling passed, and the dependency audit reported zero vulnerabilities.

Review screenshots and their evidence boundaries are recorded in `.taste-skill/learning/review.md`. These results are local/mocked-provider/simulator evidence. No learning deployment, live model precision result or physical-device voice acceptance is claimed. Run `npm run eval:learning -- --live` with the authorised server-side provider configuration before enabling automatic activation; the checked-in suite contains 102 cases and requires zero critical failures, at least 95% precision and at least 80% recall.
