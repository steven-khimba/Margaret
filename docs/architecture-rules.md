# Enforced engineering gates

`npm run check` runs ESLint with zero warnings, repository formatting, dependency boundaries, source architecture checks, guard regression fixtures, strict TypeScript, generated-contract drift, tests and production builds. CI uses the same command. `npm run deploy:site` additionally requires browser tests before invoking Cloudflare.

## Checks that fail the build

- Circular or unresolved imports; frontend-to-backend/database/Node dependencies; shared-package-to-app imports; route-to-route imports; driver imports outside composition roots; runtime imports of tests/tooling; imports of the development owner from production code.
- Unhandled promises and async callbacks passed to synchronous slots, unchecked null assertions, non-strict equality, missing braces, unused declarations, inline suppressions, unsafe evaluated code and unnecessary type assertions.
- Network calls in shared packages, environment access in the domain, browser HTTP outside the client adapter, server secret names in frontend/marketing source, oversized modules and new explicit `any` annotations.
- TypeScript checks for indexed access, optional-property semantics, fallthrough, missing returns, implicit overrides, case consistency and side-effect imports.

The architecture regression command deliberately introduces temporary violating source files using exclusive creation, checks that the dependency/type-debt guards reject them, and removes only those generated files. It also checks that lint catches floating promises, null assertions and attempted inline suppression.

## Existing debt and limits

The original prototype contains 45 explicit `any` annotations. These remain individually pinned by file, AST parent and occurrence count. The gate permits no additions or relocation to another file/annotation. This is a ratchet, not blanket full unsafe-value-flow linting. Runtime response validation and removal of those existing annotations remain engineering work.

Most files have a 500 nonblank-line ceiling. The existing web orchestrator has a temporary 850-line ceiling. The API was split into jobs, quotes, records, assistant and Google route modules; the web sidebar and form/list components were extracted. Do not increase these limits to accommodate a feature.

`minimatch` is overridden to patched version 11.0.1 or later for GHSA-g3hv-75wg-m249. ESLint, the TypeScript tooling and dependency-cruiser are exercised together by the gate; do not blindly downgrade them in response to the audit tool's suggested older major versions.

Node 24.16 or newer is required by the current tooling dependency set. The runtime and CI use the Node 24 line. Native Swift/Kotlin static-analysis gates are not included yet; the existing iOS build remains a separate CI job, and Android verification remains outstanding.
