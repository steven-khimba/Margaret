import { describe, expect, it } from "vitest";
import { voiceSessionConfig } from "../apps/api/src/voice-session-config";

describe("Spoken Eircode tool negotiation and confirmation", () => {
  it("keeps previous clients' tool schemas and introduces checking only for a capable address client", () => {
    const old = voiceSessionConfig("fixture", undefined, true, true);
    expect(
      old.delegation.responses.tools.some(
        (tool) => tool.name === "normalize_eircode",
      ),
    ).toBe(false);
    expect(
      old.delegation.responses.tools.find(
        (tool) => tool.name === "lookup_eircode",
      )?.parameters.properties,
    ).toMatchObject({ eircode: { maxLength: 32 } });
    const capable = voiceSessionConfig("fixture", undefined, true, true, true);
    expect(
      capable.delegation.responses.tools.find(
        (tool) => tool.name === "normalize_eircode",
      ),
    ).toMatchObject({
      strict: true,
      parameters: {
        additionalProperties: false,
        required: ["customer", "spoken_code"],
        properties: { spoken_code: { maxLength: 160 } },
      },
    });
    expect(
      voiceSessionConfig(
        "fixture",
        undefined,
        false,
        true,
        true,
      ).delegation.responses.tools.some(
        (tool) => tool.name === "normalize_eircode",
      ),
    ).toBe(false);
  });
  it("requires phonetic read-back and confirmation before lookup, weather use or preparing a job", () => {
    const config = voiceSessionConfig("fixture", undefined, true, true, true);
    for (const prompt of [
      config.instructions,
      config.delegation.responses.instructions,
    ]) {
      expect(prompt).toContain("O is never a letter");
      expect(prompt).toContain("zero, nought, naught, oh or ohh");
      expect(prompt).toContain("D6W");
      expect(prompt).toContain("Wait for their confirmation");
      expect(prompt).toContain("do not guess a cleaned code");
      expect(prompt).toContain("Never pad missing characters");
      expect(prompt).toContain("does not prove that an Eircode exists");
      expect(prompt).toContain(
        "before passing the returned canonical eircode to lookup_eircode, get_weather or prepare_job",
      );
    }
  });
});
