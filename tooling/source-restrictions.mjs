import ts from "typescript";

const networkNames = new Set([
  "fetch",
  "XMLHttpRequest",
  "WebSocket",
  "EventSource",
  "sendBeacon",
  "WebTransport",
]);
const globals = new Set([
  "window",
  "self",
  "globalThis",
  "global",
  "navigator",
]);
function memberName(node) {
  if (ts.isPropertyAccessExpression(node)) return node.name.text;
  if (
    ts.isElementAccessExpression(node) &&
    ts.isStringLiteralLike(node.argumentExpression)
  )
    return node.argumentExpression.text;
  return undefined;
}

// Math and Date may only be used through deterministic operations. Reject
// escaping references as well as direct calls, so aliases cannot hide a clock.
function deterministicBuiltin(node) {
  const parent = node.parent;
  if (node.text === "Date") {
    if (ts.isTypeReferenceNode(parent)) return true;
    if (ts.isNewExpression(parent) && parent.expression === node) {
      return (
        (parent.arguments?.length ?? 0) > 0 &&
        !parent.arguments.some(ts.isSpreadElement)
      );
    }
    return (
      (ts.isPropertyAccessExpression(parent) ||
        ts.isElementAccessExpression(parent)) &&
      parent.expression === node &&
      ["parse", "UTC"].includes(memberName(parent))
    );
  }
  return (
    (ts.isPropertyAccessExpression(parent) ||
      ts.isElementAccessExpression(parent)) &&
    parent.expression === node &&
    memberName(parent) !== undefined &&
    memberName(parent) !== "random"
  );
}
const ambientTimeOrRandomness = new Set([
  "crypto",
  "performance",
  "setTimeout",
  "setInterval",
  "requestAnimationFrame",
]);

export function checkSourceRestrictions(sf, file, problems) {
  const domain = file.startsWith("packages/domain/");
  const shared = file.startsWith("packages/");
  const browser =
    file.startsWith("apps/web/src/") && file !== "apps/web/src/client.ts";
  function fail(message) {
    problems.push(`${file}: ${message}`);
  }
  function visit(node) {
    if (shared || browser) {
      if (
        (ts.isIdentifier(node) && networkNames.has(node.text)) ||
        networkNames.has(memberName(node))
      ) {
        fail(
          shared
            ? "shared packages cannot perform network IO."
            : "all browser HTTP must use client.ts.",
        );
      }
      // Do not let an ambient object escape into an alias or dynamic lookup.
      if (ts.isIdentifier(node) && globals.has(node.text)) {
        const parent = node.parent;
        const staticMember =
          (ts.isPropertyAccessExpression(parent) ||
            ts.isElementAccessExpression(parent)) &&
          parent.expression === node &&
          memberName(parent) !== undefined;
        if (domain || !staticMember)
          fail(
            "ambient globals cannot be aliased, destructured or dynamically indexed across a boundary.",
          );
      }
    }
    if (domain && ts.isIdentifier(node)) {
      if (
        ambientTimeOrRandomness.has(node.text) ||
        (["Date", "Math"].includes(node.text) && !deterministicBuiltin(node))
      ) {
        fail(
          "domain code cannot use ambient time or randomness; supply values as inputs.",
        );
      }
    }
    if (
      domain &&
      ((ts.isIdentifier(node) && node.text === "process") ||
        (ts.isMetaProperty(node) &&
          node.keywordToken === ts.SyntaxKind.ImportKeyword))
    ) {
      fail("domain code cannot read environment or process state.");
    }
    if (
      ts.isCallExpression(node) &&
      node.expression.kind === ts.SyntaxKind.ImportKeyword &&
      !ts.isStringLiteralLike(node.arguments[0] ?? node)
    ) {
      fail(
        "dynamic imports require a literal path so boundaries can be checked.",
      );
    }
    ts.forEachChild(node, visit);
  }
  visit(sf);
  const scanner = ts.createScanner(
    ts.ScriptTarget.Latest,
    false,
    ts.LanguageVariant.Standard,
    sf.text,
  );
  for (
    let token = scanner.scan();
    token !== ts.SyntaxKind.EndOfFileToken;
    token = scanner.scan()
  ) {
    if (
      (token === ts.SyntaxKind.SingleLineCommentTrivia ||
        token === ts.SyntaxKind.MultiLineCommentTrivia) &&
      /eslint-(?:disable|enable)|@ts-(?:ignore|nocheck|expect-error)/.test(
        scanner.getTokenText(),
      )
    ) {
      fail("inline suppression is forbidden.");
    }
  }
}
