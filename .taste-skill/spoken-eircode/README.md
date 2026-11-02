# Spoken Eircode capture

The existing canonical validator remains strict: seven uppercase alphanumeric characters, routing key letter + two digits (with D6W as the exception), and a four-character identifier from the permitted Eircode alphabet. A regex match is format validation, not proof of an assigned address or customer identity.

New native voice clients advertise `spokenEircode`. The server exposes a read-only `normalize_eircode` tool only when that client also supports address lookup. Older clients retain the original tool schemas and operation hashes. Completed tool calls carry only the customer's label and a bounded code fragment. The native checker handles digit words, zero/nought/naught/oh/ohh/O, letter names, NATO spellings, x-ray and double/triple. Other excluded letters are not replaced with guessed digits. It rejects incomplete, overlong, contradictory or multi-code fragments instead of taking a substring or padding characters. Customer names and address text never go through this parser.

The tool returns a canonical code and phonetic read-back in groups of three and four. Every zero is spoken as zero. The call instructions require reading it back and waiting for confirmation or correction before `lookup_eircode`, weather use or job preparation. A corrected fragment is checked again. The checker performs no address lookup, job mutation or customer-memory write. Call IDs are deduplicated, checks are bounded per call, and closing a call disables its checker. Actual addresses still use the existing exact-code lookup and review before Save job.

Examples:

- `dee naught two ex are two ohh` → `D02 XR20`
- `delta zero two x-ray romeo two zero` → `D02 XR20`
- `dee six double you zero one two three` → `D6W 0123`
- `D02 X R double oh` → `D02 XR00`
- `D02 XR two eye`, two different codes or conflicting `X for Romeo` → ask again

Verification: `npm run check` (134 tests, 65 guard assertions); native lint; 25 scoped native tests including seven new checker/parser tests; final parser/helper rerun after refactoring; 10 browser journeys. No screen layouts changed in this task. Tool protocol and deterministic parsing were checked in the simulator; a real spoken call and physical iPhone are not claimed. No deployment or TestFlight upload was performed.

Primary sources: [Eircode FAQ, including O versus zero](https://www.eircode.ie/faqs), [Eircode structure](https://www.eircode.ie/what-is-eircode), [OpenAI live delegation/tool results](https://developers.openai.com/api/docs/guides/live-delegation).
