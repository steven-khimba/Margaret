import { z } from "zod";
import { customerPhone } from "../../../packages/domain/src/customers";
import type { JobInput } from "../../../packages/domain/src/index";
import { type Principal } from "../../../packages/domain/src/index";
import { jobRecord } from "../../../packages/domain/src/contracts";
import type { Database } from "../../../packages/db/src/index";
import { type Services, id, fail } from "./context";
import { digest } from "./providers";

export async function insertJob(
  tx: Database,
  p: Principal,
  input: z.infer<typeof JobInput>,
  audit: Services["audit"],
) {
  await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
    p.businessId,
  ]);
  const jobId = id();
  const customerId = input.customerId ?? id();
  let customerName = input.customer;
  let customerEmail = input.email || "";
  if (input.customerId) {
    if (input.phone) {
      fail(400, "Edit the existing customer’s phone in their customer record.");
    }
    const row =
      (
        await tx.query(
          "SELECT name,email FROM customers WHERE business_id=$1 AND id=$2",
          [p.businessId, customerId],
        )
      ).rows[0] ?? fail(404, "Customer not found");
    customerName = z.string().parse(row.name);
    customerEmail = z.string().parse(row.email);
  } else {
    let phone = "";
    if (input.phone) {
      const business = z
        .object({ country: z.enum(["IE", "GB"]) })
        .parse(
          (
            await tx.query("SELECT country FROM businesses WHERE id=$1", [
              p.businessId,
            ])
          ).rows[0],
        );
      phone =
        customerPhone(input.phone, business.country) ??
        fail(
          400,
          "Enter a full phone number, including its area or country code.",
        );
    }
    await tx.query(
      "INSERT INTO customers(id,business_id,name,email,site,phone) VALUES($1,$2,$3,$4,$5,$6)",
      [
        customerId,
        p.businessId,
        input.customer,
        input.email || "",
        input.site,
        phone,
      ],
    );
  }
  const { rows } = await tx.query(
    "INSERT INTO jobs(id,business_id,customer,email,title,site,trade,customer_id,scheduled_at,time_zone,duration_minutes) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11) RETURNING *",
    [
      jobId,
      p.businessId,
      customerName,
      customerEmail,
      input.title,
      input.site,
      input.trade,
      customerId,
      input.scheduledAt ? new Date(input.scheduledAt).toISOString() : null,
      input.timeZone ?? "Europe/Dublin",
      input.scheduledAt ? (input.durationMinutes ?? null) : null,
    ],
  );
  const job = jobRecord.passthrough().parse(rows[0]);
  await audit(tx, p, "job.created", jobId);
  return job;
}

/** The record, audit and replay result commit together. A lost HTTP reply can safely be retried. */
export async function confirmedVoiceJob(
  services: Services,
  p: Principal,
  operation: string,
  input: z.infer<typeof JobInput>,
) {
  const key = "voice-job:" + operation;
  const hash = await digest(JSON.stringify(input));
  return services.scoped(p, async (tx) => {
    await tx.query("SELECT id FROM businesses WHERE id=$1 FOR UPDATE", [
      p.businessId,
    ]);
    const existing = (
      await tx.query(
        "SELECT user_id,input_hash,state,result FROM assistant_tasks WHERE business_id=$1 AND operation_id=$2",
        [p.businessId, key],
      )
    ).rows[0];
    if (existing) {
      if (existing.user_id !== p.userId || existing.input_hash !== hash) {
        fail(
          409,
          "This job confirmation already belongs to different details.",
        );
      }
      if (existing.state !== "succeeded") {
        fail(409, "This job confirmation is still pending.");
      }
      return jobRecord.passthrough().parse(existing.result);
    }
    const job = await insertJob(tx, p, input, services.audit);
    await tx.query(
      "INSERT INTO assistant_tasks(id,business_id,user_id,operation_id,input_hash,state,result) VALUES($1,$2,$3,$4,$5,'succeeded',$6)",
      [id(), p.businessId, p.userId, key, hash, JSON.stringify(job)],
    );
    return job;
  });
}
