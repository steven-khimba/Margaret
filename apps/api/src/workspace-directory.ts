import { z } from "zod";
import type { D1Database } from "@cloudflare/workers-types";
import { fail } from "./context";

export const businessRecord = z.object({
  id: z.uuid(),
  name: z.string(),
  country: z.enum(["IE", "GB"]),
  currency: z.enum(["EUR", "GBP"]),
  owner_user_id: z.string().min(1),
});
export const workspaceIdentity = z
  .object({
    business: businessRecord,
    principal: z.object({
      userId: z.string().min(1),
      businessId: z.uuid(),
      role: z.enum(["owner", "admin", "crew"]),
    }),
  })
  .refine((value) => value.business.id === value.principal.businessId);
export const newBusiness = z.object({
  name: z.string().trim().min(1).max(160),
  country: z.enum(["IE", "GB"]),
});

export async function listBusinesses(db: D1Database, user: string) {
  const result = await db
    .prepare(
      "SELECT b.id,b.name,b.country,b.currency,m.role FROM businesses b JOIN memberships m ON m.business_id=b.id WHERE m.user_id=? ORDER BY b.id",
    )
    .bind(user)
    .all();
  return z
    .array(
      businessRecord
        .omit({ owner_user_id: true })
        .extend({ role: z.enum(["owner", "admin", "crew"]) }),
    )
    .parse(result.results);
}
export async function createBusiness(
  db: D1Database,
  user: string,
  body: unknown,
) {
  const input = newBusiness.parse(body),
    bid = crypto.randomUUID();
  try {
    // D1 batch is atomic. The unique owner key resolves concurrent creation/retry.
    await db.batch([
      db
        .prepare(
          "INSERT INTO businesses(id,name,country,currency,owner_user_id) VALUES(?,?,?,?,?)",
        )
        .bind(
          bid,
          input.name,
          input.country,
          input.country === "IE" ? "EUR" : "GBP",
          user,
        ),
      db
        .prepare(
          "INSERT INTO memberships(business_id,user_id,role) VALUES(?,?,'owner')",
        )
        .bind(bid, user),
    ]);
  } catch (error) {
    if (
      await db
        .prepare("SELECT id FROM businesses WHERE owner_user_id=?")
        .bind(user)
        .first()
    ) {
      fail(409, "You already own a business");
    }
    throw error;
  }
  return { id: bid };
}
export async function findMembership(
  db: D1Database,
  user: string,
  bid: string,
) {
  const row = await db
    .prepare(
      "SELECT b.*,m.role FROM businesses b JOIN memberships m ON m.business_id=b.id WHERE b.id=? AND m.user_id=?",
    )
    .bind(bid, user)
    .first();
  if (!row) {
    fail(403, "You do not have access to this business");
  }
  const member = businessRecord
    .extend({ role: z.enum(["owner", "admin", "crew"]) })
    .parse(row);
  return workspaceIdentity.parse({
    business: member,
    principal: { userId: user, businessId: member.id, role: member.role },
  });
}
