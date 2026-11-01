# Enforced engineering gates

`npm run check` runs ESLint with zero warnings, repository formatting, dependency boundaries, source architecture checks, guard regression fixtures, strict TypeScript and Astro typechecking, generated-contract drift, tests and production builds. CI uses the same command. `npm run deploy:site` additionally requires browser tests before invoking Cloudflare.

## Checks that fail the build

- Circular or unresolved imports; frontend-to-backend/database/Node dependencies; shared-package-to-app imports; route-to-route imports; driver imports outside composition roots; runtime imports of tests/tooling; imports of the development owner from production code.
- Astro imports, re-exports, import types, dynamic imports with literal paths, and external script modules participate in the site dependency graph. The graph applies the same boundary definitions as dependency-cruiser and checks cycles through Astro and TypeScript modules. Domain external imports are limited to the existing Zod validation dependency.
- Unhandled promises, including `void` expressions and custom thenables, and async callbacks passed to synchronous slots. UI event entrypoints must terminate with explicit rejection handling; provider mutations remain awaited inside those operations. `void` alone is never evidence of handling an error.
- Unchecked null assertions, non-strict equality, missing braces, unused declarations, inline ESLint suppressions, every TypeScript error suppression (including documented `@ts-expect-error`), unsafe evaluated code, unnecessary type assertions, array-element deletion and unsafe enum/unary-minus operations. Promise rejection callback parameters must be treated as `unknown`.
- Network references in shared packages and outside the browser client adapter, including qualified calls, bracket notation and aliases of network functions. Ambient global objects cannot escape into aliases, destructuring or dynamic indexing at these boundaries. Domain code cannot read `process` or `import.meta` state, use ambient clocks/randomness, or alias the `Date`/`Math` objects to hide such access. Date construction from explicit inputs, `Date.parse`, `Date.UTC` and deterministic Math operations remain permitted.
- Runtime JavaScript modules under `apps` or `packages` (use TypeScript so typed lint cannot be bypassed).
- Server secret names in frontend/marketing source, oversized modules and new explicit `any` annotations.
- TypeScript checks for indexed access, optional-property semantics, fallthrough, missing returns, implicit overrides, case consistency, side-effect imports, unused labels and unreachable code.
- Astro frontmatter uses typed ESLint rules and `astro check --minimumFailingSeverity warning`. Browser scripts must live in `.ts` modules referenced by `src`, so they receive the same typed lint checks as ordinary TypeScript. Inline scripts are rejected instead of falling through an untyped virtual-file path.

`npm run guards:test` proves that violating examples fail, including discarded promises, suppressions, browser/backend imports, new explicit `any`, qualified/aliased network access, environment reads, Astro type-only imports, missing imports, cycles and actual Astro type errors. A handled promise is also checked as a positive control. Fixtures use exclusive creation and are removed in a `finally` block. Run this command serially with other repository checks because the fixtures deliberately exist in the source tree while they are tested.

## Native gates

`npm run lint:native` runs SwiftLint in strict mode and ktlint over Kotlin source and Gradle Kotlin scripts. CI runs this gate in the macOS job before generating and testing the iOS project. Local prerequisites are `swiftlint` and `ktlint` on `PATH` (for example, `brew install swiftlint ktlint`). The initial verified versions are SwiftLint 0.65.1 and ktlint 1.8.0.

SwiftLint retains its default rules and adds force-unwrapping, empty-count/string, explicit-initializer, fatal-error-message and identical-operands checks. The generated Xcode project treats compiler warnings as errors. ktlint retains its standard rules, including the ban on wildcard imports. The `.editorconfig` naming policy permits the normal PascalCase convention specifically for `@Composable` functions; ordinary Kotlin functions still require camelCase. Native source policy also rejects inline suppressions, Kotlin null assertions and modules over 500 nonblank lines. No lint baselines were added.

Native lint does not establish Android build, device or integration acceptance. The iOS simulator build/tests and browser tests are separate gates; neither establishes live-provider behavior.

## Existing debt and limits

All 44 remaining legacy explicit `any` annotations have been removed. The debt register is empty and ESLint rejects explicit `any` throughout source and tests. Production code, shared packages and TypeScript scripts additionally reject unsafe assignments, returns, calls, member access and arguments. Browser responses and database rows enter as `unknown`; consumers validate the fields they use with runtime schemas. OAuth tokens, Gmail metadata, assistant responses and decrypted credentials are parsed at their boundaries. This does not claim formal verification of every database row or third-party dependency. Do not add debt entries or lint exceptions to land a change.

Most checked TypeScript/JavaScript modules have a 500 nonblank-line ceiling. The existing web orchestrator has a temporary 850-line ceiling. The API was split into jobs, quotes, records, assistant and Google route modules; the web sidebar and form/list components were extracted. Do not increase these limits to accommodate a feature.

`minimatch` is overridden to patched version 11.0.1 or later for GHSA-g3hv-75wg-m249. ESLint, the TypeScript tooling and dependency-cruiser are exercised together by the gate; do not blindly downgrade them in response to the audit tool's suggested older major versions.

Node 24.16 or newer is required by the current tooling dependency set. CI uses the Node 24 line.
