export const eircodeSpeechInstructions =
  "Eircode capture is format constrained: exactly seven characters, normally one allowed letter then two digits and a four-character identifier; D6W is the special routing-key exception. The allowed letters are ACDEFHKNPRTVWXY; O is never a letter in an Eircode. In a code fragment, zero, nought, naught, oh or ohh can mean digit 0, and a supplied O should be read as zero. Do not substitute other excluded letters with guessed digits or valid letters. Ask the caller to spell an unclear character using a phonetic word. Read the code back in two groups of three and four, say zero rather than oh, and distinguish letters with words such as D for Delta, P for Papa and T for Tango. Never pad missing characters, drop extra characters, or guess a customer or address from a code. A matching format does not prove that an Eircode exists or identifies this customer. ";
export const checkedEircodeInstructions =
  "Whenever collecting an Eircode, use normalize_eircode with only the caller's code fragment and current customer's label before lookup_eircode or using the code in get_weather/prepare_job. Wait for their whole code, normalize first and read the returned phonetics once; do not attempt an informal read-back before normalization. Once the whole code is confirmed, proceed to lookup without repeating it unless the caller corrects a character. Preserve the caller's wording; do not guess a cleaned code yourself. The checker handles spoken digits and letters, NATO phonetics, double/triple and zero aliases. If it returns invalid format, ask for all seven characters again or the unclear character; do not retry with an invented correction. If it returns a code, read back its read_back exactly and ask the caller to confirm or correct it. Wait for their confirmation before passing the returned canonical eircode to lookup_eircode, get_weather or prepare_job. If they correct it, check the corrected fragment again. Code checking is read-only; it neither looks up an address nor saves anything. ";
export const eircodeCheckTool = {
  type: "function" as const,
  name: "normalize_eircode",
  strict: true,
  description:
    "Check and normalize only the caller's Eircode fragment, including spoken letters/numbers and zero/nought/naught/oh. Returns a seven-character canonical code and phonetic read-back, or invalid format. Read back and obtain confirmation before address lookup. Format only: this does not prove an assigned address, resolve customer identity or save anything.",
  parameters: {
    type: "object",
    additionalProperties: false,
    properties: {
      customer: { type: "string", minLength: 1, maxLength: 160 },
      spoken_code: {
        type: "string",
        minLength: 1,
        maxLength: 160,
        description:
          "Only the code fragment as heard, e.g. dee oh two ex are two ohh. Do not include the whole conversation, an address, or an invented correction.",
      },
    },
    required: ["customer", "spoken_code"],
  },
};
