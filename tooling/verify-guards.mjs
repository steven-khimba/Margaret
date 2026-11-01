import { ESLint } from "eslint";
import { writeFile, unlink } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
const eslint = new ESLint();
async function expectLint(source, rule) {
  const result = await eslint.lintText(source, {
    filePath: "apps/api/src/context.ts",
  });
  if (!result.some((f) => f.messages.some((m) => m.ruleId === rule)))
    throw new Error(`Lint regression: ${rule} accepted a violating fixture`);
}
await expectLint(
  "Promise.resolve(1);",
  "@typescript-eslint/no-floating-promises",
);
await expectLint(
  "const value:string|null=null; console.error(value!);",
  "no-restricted-syntax",
);
await expectLint(
  "/* eslint-disable */\nPromise.resolve(1);",
  "@typescript-eslint/no-floating-promises",
);
const suffix = randomUUID().replaceAll("-", "");
const first = `apps/web/src/boundary-probe-${suffix}.ts`,
  second = `apps/web/src/cycle-probe-${suffix}.ts`;
function cruise(file, expected) {
  const result = spawnSync(
    process.execPath,
    [
      "node_modules/dependency-cruiser/bin/dependency-cruiser.mjs",
      file,
      "--config",
      ".dependency-cruiser.cjs",
    ],
    { encoding: "utf8" },
  );
  const output = result.stdout + result.stderr;
  if (result.status === 0 || !output.includes(expected))
    throw new Error(
      `Architecture regression: ${expected} did not reject fixture\n${output}`,
    );
}
try {
  await writeFile(first, "import '../../api/src/local';\n", { flag: "wx" });
  cruise(first, "web-is-not-a-server");
  await writeFile(first, `import './cycle-probe-${suffix}';\n`);
  await writeFile(second, `import './boundary-probe-${suffix}';\n`, {
    flag: "wx",
  });
  cruise(first, "no-cycles");
  await writeFile(first, "export const unsafe: any = 1;\n");
  const debt = spawnSync(process.execPath, ["tooling/architecture.mjs"], {
    encoding: "utf8",
  });
  if (debt.status === 0 || !debt.stderr.includes("New explicit any"))
    throw new Error("Type debt ratchet accepted a new any");
} finally {
  await unlink(first).catch(() => {});
  await unlink(second).catch(() => {});
}
console.log(
  "Guard regression fixtures rejected: floating promises, null assertions, inline suppression, browser/backend imports, cycles, and new any.",
);
