import { ESLint } from "eslint";
import { nativeSourceProblems } from "./native-policy.mjs";
import { writeFile, unlink } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { createRequire } from "node:module";
import { dirname, resolve } from "node:path";
const siteRequire = createRequire(resolve("apps/site/package.json"));
const astroBin = resolve(
  dirname(siteRequire.resolve("astro/package.json")),
  "bin/astro.mjs",
);
const eslint = new ESLint();
let assertions = 0;
async function expectLint(source, rule, filePath = "apps/api/src/context.ts") {
  const result = await eslint.lintText(source, { filePath });
  if (
    !result.some((file) =>
      file.messages.some((message) => message.ruleId === rule),
    )
  ) {
    throw new Error(
      `Lint regression: ${rule} accepted a violating fixture in ${filePath}\n${JSON.stringify(result.flatMap((f) => f.messages))}`,
    );
  }
  assertions++;
}
for (const source of [
  "Promise.resolve(1);",
  'void Promise.reject(new Error("unhandled"));',
  "/* eslint-disable */\nPromise.resolve(1);",
]) {
  await expectLint(source, "@typescript-eslint/no-floating-promises");
}
await expectLint(
  "declare const thenable: PromiseLike<void>; void thenable;",
  "@typescript-eslint/no-floating-promises",
);
await expectLint(
  "const value:string|null=null; console.error(value!);",
  "no-restricted-syntax",
);
for (const directive of ["expect-error", "ignore", "nocheck"]) {
  await expectLint(
    `// @ts-${directive} documented suppression is still forbidden\nexport const value: number = "wrong";`,
    "@typescript-eslint/ban-ts-comment",
  );
}
for (const rule of [
  "@typescript-eslint/no-unsafe-assignment",
  "@typescript-eslint/no-unsafe-member-access",
  "@typescript-eslint/no-unsafe-call",
]) {
  await expectLint(
    'const input = JSON.parse("{}"); input.performMutation();',
    rule,
  );
}
await expectLint(
  'export function boundary() { return JSON.parse("{}"); }',
  "@typescript-eslint/no-unsafe-return",
);
await expectLint(
  'declare function useText(value: string): void; useText(JSON.parse("{}"));',
  "@typescript-eslint/no-unsafe-argument",
);

const astroPath = "apps/site/src/pages/index.astro";
await expectLint(
  "---\nconst value: string | null = null;\nconst result = value!;\n---\n<p>{result}</p>",
  "no-restricted-syntax",
  astroPath,
);
await expectLint(
  '---\nvoid Promise.reject(new Error("unhandled"));\n---\n<p>Probe</p>',
  "@typescript-eslint/no-floating-promises",
  astroPath,
);
await expectLint(
  '---\nimport type { Database } from "../../../../packages/db/src/index";\n---\n<p>Probe</p>',
  "margaret/site-boundaries",
  astroPath,
);
await expectLint(
  "<script>void Promise.resolve();</script>",
  "margaret/external-astro-scripts",
  astroPath,
);
const handled = await eslint.lintText(
  'void Promise.reject(new Error("handled")).catch(() => {});',
  { filePath: "apps/api/src/context.ts" },
);
if (
  handled.some((file) =>
    file.messages.some(
      (message) => message.ruleId === "@typescript-eslint/no-floating-promises",
    ),
  )
)
  throw new Error("Handled promise was incorrectly rejected");
assertions++;

for (const [file, source, expected] of [
  [
    "probe.swift",
    "// swiftlint:disable force_unwrapping",
    "inline lint suppression",
  ],
  [
    "probe.kt",
    "// ktlint-disable standard:no-wildcard-imports",
    "inline lint suppression",
  ],
  [
    "probe.kt",
    '@Suppress("ktlint") fun example() {}',
    "inline lint suppression",
  ],
  ["probe.kt", "val example = nullable!!", "Kotlin null assertions"],
  [
    "apps/ios/Sources/Probe.swift",
    "view.buttonStyle(.glassProminent)",
    "surfaces must stay flat",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "LinearGradient(colors: palette)",
    "surfaces must stay flat",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "view.sheet(isPresented: binding) { panel }",
    "preserve accessibility text size",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "view.fullScreenCover(item: selection) { panel }",
    "preserve accessibility text size",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "view.\n sheet (isPresented: binding) { panel }",
    "preserve accessibility text size",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "Form { Text(label) }",
    "shared Margaret forms",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "Button(action).buttonStyle(.borderedProminent)",
    "shared Margaret forms",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "Color(uiColor: .systemBackground)",
    "colours belong in MargaretTheme",
  ],
]) {
  if (
    !nativeSourceProblems(source, file).some((problem) =>
      problem.includes(expected),
    )
  )
    throw new Error(`Native guard accepted ${file}: ${expected}`);
  assertions++;
}
if (
  nativeSourceProblems(
    'val text = "!! @Suppress swiftlint:disable"',
    "probe.kt",
  ).length
)
  throw new Error("Native guard treated string data as an instruction");
assertions++;

for (const [file, source] of [
  [
    "apps/ios/Sources/Probe.swift",
    'MargaretField(title: "Form { Color( .glassProminent") { input }',
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "view.margaretSheet(isPresented: binding) { panel }",
  ],
  [
    "apps/ios/Sources/Probe.swift",
    "view.margaretFullScreenCover(item: selection) { panel }",
  ],
  [
    "apps/ios/Sources/MargaretPresentation.swift",
    "content.sheet(isPresented: binding) { panel.environment(key, size) }",
  ],
  ["apps/ios/Sources/MargaretTheme.swift", "Color(uiColor: .systemBackground)"],
  ["apps/ios/Tests/Probe.swift", "Color(uiColor: .systemBackground)"],
]) {
  if (nativeSourceProblems(source, file).length)
    throw new Error(`Native design guard rejected allowed source in ${file}`);
  assertions++;
}

const suffix = randomUUID().replaceAll("-", "");
const created = new Set();
const web = `apps/web/src/boundary-probe-${suffix}.ts`;
const domain = `packages/domain/src/boundary-probe-${suffix}.ts`;
const astro = `apps/site/src/pages/boundary-probe-${suffix}.astro`;
const second = `apps/site/src/pages/cycle-probe-${suffix}.astro`;
async function fixture(path, source) {
  await writeFile(path, source, created.has(path) ? {} : { flag: "wx" });
  created.add(path);
}
async function remove(path) {
  await unlink(path);
  created.delete(path);
}
function reject(args, expected, file) {
  const result = spawnSync(process.execPath, args, {
    encoding: "utf8",
    timeout: 60000,
  });
  const output = result.stdout + result.stderr;
  if (
    result.error ||
    result.status === null ||
    result.status === 0 ||
    !output.includes(expected) ||
    (file && !output.includes(file))
  ) {
    throw new Error(
      `Guard regression: ${expected} did not reject fixture\n${result.error ?? ""}\n${output}`,
    );
  }
  assertions++;
}
const architecture = ["tooling/architecture.mjs"];
const cruise = (file, expected) =>
  reject(
    [
      "node_modules/dependency-cruiser/bin/dependency-cruiser.mjs",
      file,
      "--config",
      ".dependency-cruiser.cjs",
    ],
    expected,
    file,
  );
try {
  await fixture(web, "import '../../api/src/local';\n");
  cruise(web, "web-is-not-a-server");
  await fixture(web, "export const unsafe: any = 1;\n");
  reject(architecture, "New explicit any", web);
  for (const expression of [
    'fetch("/api")',
    'window.fetch("/api")',
    'globalThis["fetch"]("/api")',
    '(() => { const send = fetch; return send("/api"); })()',
    'navigator.sendBeacon("/api", "payload")',
  ]) {
    await fixture(web, `export const send = () => ${expression};\n`);
    reject(architecture, "all browser HTTP must use client.ts", web);
  }
  await fixture(
    web,
    'export const send = () => { const target = window; return target["fetch"]("/api"); };\n',
  );
  reject(architecture, "ambient globals", web);
  await remove(web);
  for (const expression of [
    'fetch("https://example.invalid")',
    'globalThis.fetch("https://example.invalid")',
    'globalThis["fetch"]("https://example.invalid")',
  ]) {
    await fixture(domain, `export const send = () => ${expression};\n`);
    reject(architecture, "shared packages cannot perform network IO", domain);
  }
  for (const expression of ["process.env.NODE_ENV", "import.meta.env.MODE"]) {
    await fixture(domain, `export const environment = () => ${expression};\n`);
    reject(architecture, "domain code cannot read environment", domain);
  }
  await fixture(
    domain,
    '// @ts-expect-error documented suppression\nexport const value: number = "wrong";\n',
  );
  reject(architecture, "inline suppression is forbidden", domain);
  for (const source of [
    "export const value = () => Date.now();",
    "export const value = () => new Date();",
    'export const value = () => Date["now"]();',
    "const Clock = Date; export const value = () => new Clock();",
    "export const value = () => Math.random();",
    'export const value = () => Math["random"]();',
    "const { random } = Math; export const value = () => random();",
    "export const value = () => crypto.randomUUID();",
    "export const value = () => crypto.getRandomValues(new Uint8Array(4));",
    "export const value = () => performance.now();",
  ]) {
    await fixture(domain, source);
    reject(
      architecture,
      "domain code cannot use ambient time or randomness",
      domain,
    );
  }
  await fixture(
    domain,
    'export const value = (timestamp: number, random: number) => [new Date(timestamp), Date.UTC(2026, 0, 1), Date.parse("2026-01-01T00:00:00Z"), Math.floor(random * 10)];',
  );
  const deterministic = spawnSync(process.execPath, architecture, {
    encoding: "utf8",
    timeout: 60000,
  });
  if (deterministic.error || deterministic.status !== 0)
    throw new Error(
      `Deterministic inputs rejected: ${deterministic.stdout}${deterministic.stderr}`,
    );
  assertions++;
  await fixture(domain, 'import "node:fs";\n');
  cruise(domain, "domain-has-no-node-runtime");
  await remove(domain);
  for (const statement of [
    'import type { Database } from "../../../../packages/db/src/index";',
    'export type { Database } from "../../../../packages/db/src/index";',
    'type Db = import("../../../../packages/db/src/index").Database;',
    'const backend = import("../../../api/src/server");',
  ]) {
    await fixture(astro, `---\n${statement}\n---\n<p>Probe</p>\n`);
    reject(architecture, "site-is-independent", astro);
  }
  await fixture(astro, '---\nimport "node:fs";\n---\n<p>Probe</p>\n');
  reject(architecture, "site-has-no-node-runtime", astro);
  await fixture(
    astro,
    '---\nimport "./does-not-exist.astro";\n---\n<p>Probe</p>\n',
  );
  reject(architecture, "resolve-all-imports", astro);
  await fixture(
    astro,
    `---\nimport "./cycle-probe-${suffix}.astro";\n---\n<p>Probe</p>\n`,
  );
  await fixture(
    second,
    `---\nimport "./boundary-probe-${suffix}.astro";\n---\n<p>Probe</p>\n`,
  );
  reject(architecture, "no-cycles", astro);
  await remove(second);
  await fixture(
    astro,
    '---\nconst count: number = "wrong";\n---\n<p>{count}</p>\n',
  );
  reject(
    [
      astroBin,
      "check",
      "--root",
      "apps/site",
      "--minimumFailingSeverity",
      "warning",
    ],
    "not assignable to type",
    `boundary-probe-${suffix}.astro`,
  );
} finally {
  for (const path of created) await unlink(path);
}
console.log(
  `Guard regression checks passed (${assertions} positive/negative assertions, including Astro types and dependency graph).`,
);
