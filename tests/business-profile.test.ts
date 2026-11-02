import { expect, it } from "vitest";
import { readFile } from "node:fs/promises";
import {
  commercialDocument,
  documentContact,
  documentProfile,
} from "../packages/domain/src/documents";
import { canonical, digest } from "../apps/api/src/providers";
import { workspace } from "./helpers/workspace";

const legacy = {
  version: 0,
  legalName: "Garden Works",
  address: "1 Test Road\nDublin",
  contact: "Existing contact information",
  vatStatus: "registered",
  vatNumber: "IE-TEST",
  defaultTaxBps: 1350,
  paymentDetails: "Bank transfer",
};
const details = {
  displayEmail: "office@example.test",
  phone: "+353 1 555 0100",
  terms: "Payment within 14 days.\nAdditional work requires agreement.",
};

it("round-trips business details, preserves fields from older clients and rejects stale saves", async () => {
  const f = await workspace();
  try {
    const saved = await f.request("/api/document-profile", "PUT", {
      ...legacy,
      ...details,
    });
    expect(saved.status).toBe(200);
    const first = documentProfile.parse(await saved.json());
    expect(first).toEqual({ ...legacy, ...details, version: 1 });
    const read = documentProfile.parse(
      await (await f.request("/api/document-profile")).json(),
    );
    expect(read).toEqual(first);
    expect(documentContact(read)).toBe(
      "office@example.test\n+353 1 555 0100\nExisting contact information",
    );
    // A previous app version has no separate contact fields or default terms.
    const older = await f.request("/api/document-profile", "PUT", {
      ...legacy,
      version: 1,
      address: "2 Test Road, Dublin",
    });
    expect(documentProfile.parse(await older.json())).toMatchObject({
      ...details,
      version: 2,
    });
    expect(
      (await f.request("/api/document-profile", "PUT", first)).status,
    ).toBe(409);
    const clear = await f.request("/api/document-profile", "PUT", {
      ...legacy,
      version: 2,
      displayEmail: "",
      phone: "",
      terms: "",
    });
    expect(documentProfile.parse(await clear.json())).toMatchObject({
      displayEmail: "",
      phone: "",
      terms: "",
      version: 3,
    });
  } finally {
    await f.close();
  }
});

it("validates contact fields and terms and retains owner and tenant boundaries", async () => {
  const f = await workspace();
  try {
    for (const invalid of [
      { displayEmail: "not an email" },
      { phone: "x".repeat(81) },
      { terms: "x".repeat(5001) },
      { terms: "Hidden\u0000control" },
    ]) {
      expect(
        (
          await f.request("/api/document-profile", "PUT", {
            ...legacy,
            ...invalid,
          })
        ).status,
      ).toBe(400);
    }
    expect(
      (
        await f.request(
          "/api/document-profile",
          "PUT",
          { ...legacy, ...details },
          {
            "X-Business-Id": "other-business",
          },
        )
      ).status,
    ).toBe(403);
    await f.db.query(
      "UPDATE memberships SET role='admin' WHERE user_id='local-owner'",
    );
    expect(
      (
        await f.request("/api/document-profile", "PUT", {
          ...legacy,
          ...details,
        })
      ).status,
    ).toBe(403);
    expect(
      documentProfile.parse(
        await (await f.request("/api/document-profile")).json(),
      ).version,
    ).toBe(0);
  } finally {
    await f.close();
  }
});

it("does not add new fields or change hashes when reading historical document snapshots", async () => {
  const raw: unknown = JSON.parse(
    await readFile(
      new URL(
        "../apps/ios/Tests/Fixtures/commercial-document.json",
        import.meta.url,
      ),
      "utf8",
    ),
  );
  const record = commercialDocument.parse(raw);
  expect(record.snapshot.seller).not.toHaveProperty("displayEmail");
  expect(record.snapshot.seller).not.toHaveProperty("phone");
  expect(record.snapshot.seller).not.toHaveProperty("terms");
  expect(await digest(canonical(record.snapshot))).toBe(record.contentHash);
  expect(documentProfile.parse(legacy)).toEqual(legacy);
});
