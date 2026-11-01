import { readFile, readdir, stat } from "node:fs/promises";
import { dirname, relative, resolve } from "node:path";
import { createRequire, isBuiltin } from "node:module";
import { parseForESLint } from "astro-eslint-parser";
import tseslint from "typescript-eslint";
import ts from "typescript";
const require = createRequire(import.meta.url);
const { forbidden } = require("../.dependency-cruiser.cjs");
const root = process.cwd();
const config = ts.readConfigFile(
  resolve(root, "tsconfig.json"),
  ts.sys.readFile,
);
const { options } = ts.parseJsonConfigFileContent(config.config, ts.sys, root);
const name = (path) => relative(root, path).replaceAll("\\", "/");
const sourceExtension = /\.(?:astro|[cm]?[jt]sx?)$/;

async function sourceFiles(dir) {
  const files = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    if (
      ["node_modules", "dist", ".astro", ".wrangler", "public"].includes(
        entry.name,
      )
    )
      continue;
    const path = resolve(dir, entry.name);
    if (entry.isDirectory()) files.push(...(await sourceFiles(path)));
    else if (sourceExtension.test(path)) files.push(path);
  }
  return files;
}
async function resolveImport(specifier, file) {
  if (isBuiltin(specifier)) return specifier;
  if (specifier.startsWith(".") || specifier.startsWith("/")) {
    const candidate = resolve(dirname(file), specifier);
    if (
      await stat(candidate)
        .then((s) => s.isFile())
        .catch(() => false)
    )
      return candidate;
  }
  return ts.resolveModuleName(specifier, file, options, ts.sys).resolvedModule
    ?.resolvedFileName;
}
function matches(filter, file, core) {
  return (
    (!filter.path || new RegExp(filter.path).test(file)) &&
    (!filter.pathNot || !new RegExp(filter.pathNot).test(file)) &&
    (!filter.dependencyTypes ||
      (core && filter.dependencyTypes.includes("core")))
  );
}
function imports(source, file) {
  const result = [];
  if (file.endsWith(".astro")) {
    const parsed = parseForESLint(source, {
      filePath: file,
      parser: tseslint.parser,
    });
    function visit(node) {
      if (
        [
          "ImportDeclaration",
          "ExportNamedDeclaration",
          "ExportAllDeclaration",
        ].includes(node.type) &&
        node.source
      )
        result.push(node.source.value);
      if (node.type === "ImportExpression") result.push(node.source.value);
      if (node.type === "TSImportType")
        result.push(node.argument?.value ?? node.argument?.literal?.value);
      if (node.type === "JSXOpeningElement" && node.name.name === "script") {
        const src = node.attributes.find((a) => a.name?.name === "src");
        if (src) result.push(src.value?.value);
      }
      for (const key of parsed.visitorKeys[node.type] ?? []) {
        const value = node[key];
        for (const child of Array.isArray(value) ? value : [value])
          if (child?.type) visit(child);
      }
    }
    visit(parsed.ast);
  } else {
    const sf = ts.createSourceFile(file, source, ts.ScriptTarget.Latest, true);
    function visit(node) {
      if (
        (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) &&
        node.moduleSpecifier
      )
        result.push(node.moduleSpecifier.text);
      if (ts.isImportTypeNode(node)) result.push(node.argument.literal?.text);
      if (
        ts.isCallExpression(node) &&
        node.expression.kind === ts.SyntaxKind.ImportKeyword
      )
        result.push(node.arguments[0]?.text);
      ts.forEachChild(node, visit);
    }
    visit(sf);
  }
  return result;
}

// dependency-cruiser does not parse Astro. Traverse its imports, re-exports,
// import types and external browser scripts, applying the same boundary rules.
export async function checkSiteGraph(problems) {
  const visited = new Set();
  const active = new Set();
  async function visit(file) {
    if (active.has(file)) {
      problems.push(`${name(file)}: no-cycles (site graph).`);
      return;
    }
    if (visited.has(file)) return;
    visited.add(file);
    active.add(file);
    const source = await readFile(file, "utf8");
    for (const specifier of imports(source, file)) {
      if (typeof specifier !== "string") {
        problems.push(
          `${name(file)}: imports and script sources must be literal paths.`,
        );
        continue;
      }
      const target = await resolveImport(specifier, file);
      if (!target) {
        problems.push(`${name(file)}: resolve-all-imports: ${specifier}`);
        continue;
      }
      const core = isBuiltin(target);
      const targetName = core ? target : name(target);
      for (const boundary of forbidden) {
        if (boundary.to.circular || boundary.to.couldNotResolve) continue;
        if (
          matches(boundary.from, name(file), false) &&
          matches(boundary.to, targetName, core)
        )
          problems.push(`${name(file)}: ${boundary.name}: ${targetName}`);
      }
      if (
        !core &&
        !targetName.split("/").includes("node_modules") &&
        sourceExtension.test(target)
      )
        await visit(target);
    }
    active.delete(file);
  }
  for (const file of await sourceFiles(resolve(root, "apps/site")))
    await visit(file);
}
