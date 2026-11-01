import { isBuiltin } from "node:module";
import { relative, resolve, dirname } from "node:path";

const root = process.cwd();
const rule = (create) => ({ meta: { type: "problem", schema: [] }, create });

export default {
  rules: {
    "site-boundaries": rule((context) => {
      const file = relative(root, context.physicalFilename).replaceAll(
        "\\",
        "/",
      );
      if (!file.startsWith("apps/site/")) return {};
      function check(node, value) {
        if (typeof value !== "string") {
          context.report({
            node,
            message: "Imports must use literal module paths.",
          });
          return;
        }
        const target = value.startsWith(".")
          ? relative(
              root,
              resolve(dirname(context.physicalFilename), value),
            ).replaceAll("\\", "/")
          : value;
        if (
          isBuiltin(value) ||
          /^(apps\/(api|web)\/|packages\/(?!domain\/)|tests\/|scripts\/|tooling\/)/.test(
            target,
          )
        ) {
          context.report({
            node,
            message:
              "Marketing code cannot import server, database, Node, test or tooling modules (including types).",
          });
        }
      }
      return {
        ImportDeclaration: (node) => check(node, node.source.value),
        ExportNamedDeclaration: (node) => {
          if (node.source) check(node, node.source.value);
        },
        ExportAllDeclaration: (node) => check(node, node.source.value),
        ImportExpression: (node) => check(node, node.source.value),
        TSImportType: (node) =>
          check(node, node.argument?.value ?? node.argument?.literal?.value),
      };
    }),
    "external-astro-scripts": rule((context) => ({
      JSXElement(node) {
        if (node.openingElement.name.name !== "script") return;
        if (
          node.children.some((child) =>
            context.sourceCode.getText(child).trim(),
          )
        ) {
          context.report({
            node,
            message:
              "Move browser scripts to a .ts module referenced by src so strict typed lint checks every script.",
          });
        }
      },
    })),
  },
};
