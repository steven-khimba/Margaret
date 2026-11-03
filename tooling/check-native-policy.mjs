import { checkNativePolicy } from "./native-policy.mjs";

const problems = [];
await checkNativePolicy(problems);
if (problems.length) {
  console.error(problems.join("\n"));
  process.exitCode = 1;
} else {
  console.log("Native source policy passed.");
}
