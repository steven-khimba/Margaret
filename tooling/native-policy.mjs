import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";

export function nativeSourceProblems(source, file) {
  const problems = [];
  // Exclude string contents before looking for annotations/operators; comments
  // are inspected separately so directive-like customer text is not a violation.
  const code = source.replace(
    /"""[\s\S]*?"""|"(?:\\.|[^"\\])*"|\/\/[^\r\n]*|\/\*[\s\S]*?\*\//g,
    (token) => {
      if (token.startsWith("//") || token.startsWith("/*")) {
        if (
          /swiftlint:(?:disable|enable)|ktlint-(?:disable|enable)/.test(token)
        )
          problems.push(
            `${file}: native inline lint suppression is forbidden.`,
          );
      }
      return " ";
    },
  );
  if (/\.(kt|kts)$/.test(file)) {
    if (/@(?:file:)?Suppress(?:Lint)?\b/.test(code))
      problems.push(`${file}: native inline lint suppression is forbidden.`);
    if (/!!/.test(code))
      problems.push(
        `${file}: Kotlin null assertions are forbidden; check or validate the value.`,
      );
  }
  if (file.startsWith("apps/ios/Sources/") && file.endsWith(".swift")) {
    if (
      !file.endsWith("/MargaretPresentation.swift") &&
      /\.\s*(?:sheet|fullScreenCover)\s*\(/.test(code)
    )
      problems.push(
        `${file}: use margaretSheet or margaretFullScreenCover to preserve accessibility text size.`,
      );
    if (
      /\.glass(?:Prominent|Effect)?\b|\b(?:Linear|Radial|Angular)Gradient\s*\(/.test(
        code,
      )
    )
      problems.push(
        `${file}: native surfaces must stay flat; use Margaret components.`,
      );
    if (
      /\bForm\s*\{|\.listStyle\s*\(|\.buttonStyle\s*\(\s*\.(?:bordered|borderedProminent)/.test(
        code,
      )
    )
      problems.push(`${file}: use shared Margaret forms and button styles.`);
    if (
      !file.endsWith("/MargaretTheme.swift") &&
      /\b(?:UI)?Color\s*\(/.test(code)
    )
      problems.push(`${file}: native colours belong in MargaretTheme.swift.`);
  }
  const lines = source
    .split("\n")
    .filter((line) => line.trim() && !line.trim().startsWith("//")).length;
  if (lines > 500)
    problems.push(
      `${file}: ${lines} nonblank lines exceeds 500; extract a cohesive module.`,
    );
  return problems;
}

export async function checkNativePolicy(problems) {
  async function walk(dir) {
    for (const entry of await readdir(dir, { withFileTypes: true })) {
      if (["build", ".gradle", "Margaret.xcodeproj"].includes(entry.name))
        continue;
      const file = join(dir, entry.name);
      if (entry.isDirectory()) await walk(file);
      else if (/\.(swift|kt|kts)$/.test(file))
        problems.push(
          ...nativeSourceProblems(await readFile(file, "utf8"), file),
        );
    }
  }
  await walk("apps/ios");
  await walk("apps/android");
}
