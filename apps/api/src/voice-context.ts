import type { selectedContext } from "./learning-context";
import type { voiceJobOverview } from "./job-search";
import type { documentStyleContext } from "./document-records";
import { fail } from "./http-error";

type VoiceContext = Awaited<ReturnType<typeof selectedContext>> & {
  jobOverview: Awaited<ReturnType<typeof voiceJobOverview>>;
  documentTemplate?: Awaited<ReturnType<typeof documentStyleContext>>;
};

/** The provider echoes context twice inside JSON instructions at startup. */
export function boundedVoiceContext(input: VoiceContext) {
  const context = {
    ...input,
    jobs: [...input.jobs],
    notes: [...input.notes],
    memories: [...input.memories],
    jobOverview: { ...input.jobOverview, jobs: [...input.jobOverview.jobs] },
    contextOmissions: {
      overviewJobs: 0,
      notes: 0,
      memories: 0,
      selectedJobs: 0,
    },
  };
  let serialized = JSON.stringify(context);
  const bytes = (value: unknown) =>
    new TextEncoder().encode(JSON.stringify(value)).byteLength;
  let size = bytes(context);
  while (size > 65536) {
    // Remove enough whole entries in one pass; repeatedly serializing a large
    // notebook for every overview row would spend the Worker's CPU budget.
    const trim = <T>(entries: T[], removed: () => void) => {
      let freed = 0;
      while (entries.length && freed < size - 65536) {
        freed += bytes(entries.pop()) + 1;
        removed();
      }
    };
    if (context.jobOverview.jobs.length) {
      trim(context.jobOverview.jobs, () => {
        context.contextOmissions.overviewJobs += 1;
      });
      context.jobOverview.nextOffset =
        context.jobOverview.offset + context.jobOverview.jobs.length;
    } else if (context.notes.length) {
      trim(context.notes, () => {
        context.contextOmissions.notes += 1;
      });
    } else if (context.memories.length) {
      trim(context.memories, () => {
        context.contextOmissions.memories += 1;
      });
    } else if (context.jobs.length) {
      trim(context.jobs, () => {
        context.contextOmissions.selectedJobs += 1;
      });
    } else {
      fail(
        503,
        "This call's selected context is too large. Open a smaller context before calling.",
      );
    }
    serialized = JSON.stringify(context);
    size = new TextEncoder().encode(serialized).byteLength;
  }
  return serialized;
}
