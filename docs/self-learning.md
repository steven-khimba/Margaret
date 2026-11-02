# Customer-isolated learning

Learning is opt-in per business and restricted to authenticated owner input. Automatic candidates use a finite vocabulary for tone, detail, presentation, contact-time preferences and planning habits. Other suggestions require review. Money, tax, contractual permission and action approval remain outside learning authority.

## Identity and context

Customers have stable IDs. Identical names, addresses and shared contact details never merge records. New enquiries can select an existing customer or create a separate record; Gmail imports remain separate until explicitly linked.

Every memory, conversation, learning source and draft has a business, customer or job scope. SQL filters identity before relevance ranking. Business-only conversations receive no recent customer jobs, notes or customer memories. Customer tasks receive business preferences and the selected customer's records; job tasks add only that job's details. Context-free mention of a name is not authority to retrieve a customer.

Linking a job to another customer increments its context version, retires the old scope, cancels pending extraction and moves prior job memories into the original customer's review queue. They remain inactive until the owner explicitly confirms their wider customer scope. New clients also pin note writes and saved draft wording to the customer and context version that were displayed; a late save after relinking is rejected. The relink action warns before clearing the current unsaved note. Notes retain their original customer and job-context version and do not appear in a relinked context. Relinking is rejected once any quote exists, preserving commercial documents and public quote identity. Old conversations remain historical records of their original scope and cannot continue under the new customer. Responses, drafts and retries validate their context generation and memory versions before returning cached content.

Job-based content submissions carry the customer ID and context version captured when the owner selected the job. A stale selection is rejected before context retrieval or learning-source creation, including when a job moves away from and back to the same customer. Refresh or update older clients before using these endpoints.

iOS note drafts persist their original customer and context version across restart, refresh and undo. A relink blocks saving the old draft. Unbound drafts from older app versions remain readable; the owner must clear them before starting a new note. They are never assigned to the latest customer automatically. Note reads carry the same selected identity; late responses are checked before display, and retrieval uses the captured customer/version even if a relink occurs between database reads.

Pending native job and note saves persist their original request and operation key in the same protected workspace snapshot as the draft. Note options, including exclusion from learning, survive restart and clear/undo. Retries confirm the original submission before accepting later writing as a new save. Customer label refreshes cannot change a pending enquiry. Successful completion clears the pending request and unchanged draft atomically; local write failure retains both. Confirmed validation rejections allow correction, while lost replies and server failures retain the original operation. Previously stored request keys are adopted before retrying.

## Activation and evidence

An explicit preference needs one exact owner excerpt. Inference needs three distinct conversations, calls or jobs in the same scope. Repeated turns and quote edits within one source group count once. An explicit correction may supersede an inferred preference; confirmed conflicts require review. Customer messages, imports, quoted instructions and assistant replies are excluded as independent evidence by the extraction contract.

The bounded structured-output extractor proposes candidates. Deterministic code checks allowed categories/values, exact evidence, identity, independent evidence counts, suppression and conflicts. This limits activation; it does not make model interpretation infallible. Provider-backed evaluation is a release gate.

Unclassified manually confirmed preferences conservatively require review for competing automatic preferences. Unrelated confirmed facts and procedures do not block automatic preference activation.

## Processing and controls

Successful source writes enqueue durable jobs. One job is processed per worker tick with a one-minute lease and at most three provider attempts. Each attempt counts toward a separate 100-attempt monthly business allowance, configurable through `LEARNING_TASK_CAP`. Missing keys and exhausted allowance preserve queued work. Pausing invalidates pending and in-flight work; resuming learns from new sources only.

Owners can inspect, correct, confirm, reject or forget memories and inspect retained supporting sources. Conversations and transcripts remain until explicitly deleted. Deletion keeps memories by default; the optional removal applies to automatic memories, preserving manually confirmed memories. Forgetting clears the memory and evidence and stores a content-free hash suppression so old queued evidence cannot recreate it. Explicit manual instructions may establish a preference again.

Text and draft operations require idempotency keys, count toward the existing AI task allowance, and never execute business actions. Drafts remain editable suggestions; saving one as a note is explicit and excluded from learning to prevent feedback loops.

A definitively failed text or draft operation can retry with its existing idempotency key. Each provider attempt counts toward the business AI allowance; concurrent pending attempts remain blocked and successful retries return the cached result. Retry does not duplicate the owner turn or draft.

Owners and admins can read and delete their own conversation history. Admins cannot access another author’s conversations or remove learned memories. After a job is relinked, historical conversations remain available under the original customer, with continuation disabled. They never appear as the new customer’s history.

Fresh private SQLite and PostgreSQL stores include customer identity and note context protections directly in their current schemas. Notes remain bound to the customer and context version under which they were saved; relinking a job excludes its previous customer notes from active context. There are no legacy upgrade fixtures or memory backfills; greenfield stores are recreated after schema changes.

## Voice

The private production Worker enables `RETAIN_VOICE_TRANSCRIPTS=true`. New owner calls retain both caller and assistant text even while business learning is paused. Explicitly excluded calls and non-owner calls remain excluded from capture. This does not recover earlier calls whose transcripts were not captured or change their exclusion. Retained transcripts remain in the business's private SQLite Durable Object until explicitly deleted, and are available through authenticated conversation history and export. Raw audio is not retained.

Retention is separate from extraction and model training. `ENABLE_LEARNING=false` keeps the production learning worker off; paused business learning creates no learning sources or extraction jobs. Resuming learning uses new sources only. This change does not submit a training dataset or enable provider recording. Future dataset preparation must preserve speaker roles, completion status, business/customer scope, exclusions and deletion requests.

The private business Durable Object attaches a server-authenticated provider sideband before returning the SDP answer. Only provider transcript events enter learning. Caller and assistant fragments retain event identity and timing; reflected audio is discarded. The application cannot cryptographically identify who spoke into an owner's microphone; owners must review unexpected memories.

Learning waits for a confirmed `session.closed` event. Missing attachment, broken coverage, oversized transcripts or uncertain finalisation leave the call incomplete and prevent activation. Changing customers requires a separate call. Existing bounded voice job preparation and explicit native confirmation are preserved.

Call cleanup and learning share an earliest-deadline scheduler. Call expiry and ambiguous hangup reconciliation run before extraction. Long model requests do not hold business transactions.

## Configuration and release gates

- `ENABLE_ASSISTANT=true` enables text responses and drafts in the private production workspace; the server-only `OPENAI_API_KEY` is required.
- `ENABLE_LEARNING=true` enables extraction. Default activation is shadow mode: suggestions stay in review.
- `LEARNING_MODE=automatic` permits eligible automatic activation after evaluation passes. Business opt-in remains required in both modes.
- `ENABLE_LIVE=true` separately enables voice. None of these flags belongs on the public marketing Worker.
- `RETAIN_VOICE_TRANSCRIPTS=true` retains new, non-excluded owner voice transcripts independently of business learning opt-in. It does not enable extraction or training.

Do not enable automatic activation until the versioned evaluation set has zero customer leaks, zero consequential-rule auto-activations and at least 95% eligible-preference precision with the configured model. Local fixtures do not establish these model-quality measurements. Live provider access and physical iPhone voice/transcript checks remain separate acceptance evidence.

## Local verification receipt

The review fixes passed `npm run check` with 119 tests and 65 architecture guard assertions, ten Chrome journeys, native lint, all 39 native unit/visual tests and four distinct authenticated simulator UI journeys. The relink journey was exercised in light/dark appearance and with maximum accessibility text. Those historical upgrade fixtures have since been replaced by current-schema initialization coverage under the greenfield storage policy.

Worker dry-run bundling passed and the dependency audit reported zero vulnerabilities. Review screenshots and the final browser inspector report are in `.taste-skill/learning/fixes/`. These are local, mocked-provider and iOS simulator results. No deployment, live model precision result or physical-device voice acceptance is claimed. Run `npm run eval:learning -- --live` with the authorised server-side provider configuration before enabling automatic activation; the checked-in suite contains 102 cases and requires zero critical failures, at least 95% precision and at least 80% recall.
