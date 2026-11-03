import {
  ScheduleInput,
  voiceScheduleSubmission,
} from "../../../packages/domain/src/schedule";
import { jobRecord } from "../../../packages/domain/src/contracts";
import { type Services, fail } from "./context";
import { updateSchedule } from "./job-schedule";
import { recordedMutation } from "./recorded-mutation";
export function registerSchedule(services: Services) {
  const { app, office, scoped } = services;
  app.patch("/api/jobs/:id/schedule", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = ScheduleInput.parse(await c.req.json());
    return c.json(
      await scoped(p, (tx) =>
        updateSchedule(services, tx, p, c.req.param("id"), input),
      ),
    );
  });
  app.post("/api/voice/schedule", async (c) => {
    const p = c.get("principal");
    office(p);
    const input = voiceScheduleSubmission.parse(await c.req.json());
    return c.json(
      await recordedMutation(
        services,
        p,
        "voice-schedule:" + input.operation,
        input,
        jobRecord.passthrough(),
        (tx) => updateSchedule(services, tx, p, input.jobId, input.change),
        async (tx) => {
          const selected = await services.job(tx, p, input.jobId, {
            lock: true,
          });
          if (selected.archived_at) {
            fail(409, "Restore this job before changing its planned time.");
          }
          if (
            selected.customer_id !== input.change.customerId ||
            selected.context_version !== input.change.contextVersion
          ) {
            fail(
              409,
              "This job’s customer changed. Reopen the job before changing its planned time.",
            );
          }
        },
      ),
    );
  });
}
