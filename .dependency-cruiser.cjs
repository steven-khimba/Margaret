/** Executable module boundaries. Do not turn errors into warnings to land a change. */
module.exports = {
  forbidden: [
    { name: "no-cycles", severity: "error", from: {}, to: { circular: true } },
    {
      name: "resolve-all-imports",
      severity: "error",
      from: {},
      to: { couldNotResolve: true },
    },
    {
      name: "web-is-not-a-server",
      severity: "error",
      from: { path: "^apps/web/" },
      to: { path: "^(apps/(api|site)/|packages/db/|node:)" },
    },
    {
      name: "site-is-independent",
      severity: "error",
      from: { path: "^apps/site/" },
      to: { path: "^(apps/(api|web)/|packages/db/)" },
    },
    {
      name: "api-does-not-import-ui",
      severity: "error",
      from: { path: "^apps/api/" },
      to: { path: "^apps/(web|site)/" },
    },
    {
      name: "packages-never-import-apps",
      severity: "error",
      from: { path: "^packages/" },
      to: { path: "^apps/" },
    },
    {
      name: "domain-stays-independent",
      severity: "error",
      from: { path: "^packages/domain/" },
      to: { path: "^packages/(?!domain/)" },
    },
    {
      name: "database-port-is-independent",
      severity: "error",
      from: { path: "^packages/db/" },
      to: { path: "^(apps/|packages/(?!db/))" },
    },
    {
      name: "runtime-never-imports-test-or-tooling",
      severity: "error",
      from: { path: "^(apps/[^/]+/(src/|worker\\.ts$)|packages/)" },
      to: { path: "^(tests/|scripts/|tooling/)" },
    },
    {
      name: "database-drivers-only-at-composition-roots",
      severity: "error",
      from: {
        path: "^(apps/|packages/)",
        pathNot: "^apps/api/src/(local|worker)\\.ts$",
      },
      to: { path: "(^|node_modules/)(pg|@electric-sql/pglite)(/|$)" },
    },
    {
      name: "production-never-imports-local-owner",
      severity: "error",
      from: { path: "^apps/api/src/", pathNot: "^apps/api/src/local\\.ts$" },
      to: { path: "^apps/api/src/local\\.ts$" },
    },
    {
      name: "route-modules-do-not-call-each-other",
      severity: "error",
      from: { path: "^apps/api/src/routes-" },
      to: { path: "^apps/api/src/(routes-|server\\.ts)" },
    },
    {
      name: "domain-has-no-node-runtime",
      severity: "error",
      from: { path: "^packages/domain/" },
      to: { dependencyTypes: ["core"] },
    },
    {
      name: "web-has-no-node-runtime",
      severity: "error",
      from: { path: "^apps/web/src/" },
      to: { dependencyTypes: ["core"] },
    },
    {
      name: "site-has-no-node-runtime",
      severity: "error",
      from: { path: "^apps/site/" },
      to: { dependencyTypes: ["core"] },
    },
    {
      name: "domain-external-dependencies-are-validation-only",
      severity: "error",
      from: { path: "^packages/domain/" },
      to: { path: "(^|/)node_modules/", pathNot: "(^|/)node_modules/zod/" },
    },
  ],
  options: {
    doNotFollow: { path: "node_modules" },
    tsConfig: { fileName: "tsconfig.json" },
    tsPreCompilationDeps: true,
    exclude: "(^|/)(node_modules|dist|\\.astro|\\.data|\\.wrangler)/",
    enhancedResolveOptions: {
      conditionNames: ["import", "node", "default"],
      exportsFields: ["exports"],
      mainFields: ["module", "main"],
      extensions: [".ts", ".tsx", ".js", ".mjs", ".cjs", ".json"],
    },
  },
};
