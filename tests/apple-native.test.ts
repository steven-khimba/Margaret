import { afterEach, describe, expect, it, vi } from "vitest";
import { exportJWK, generateKeyPair, SignJWT } from "jose";
import { z } from "zod";
import { authentication } from "./helpers/authentication";

const origin = "https://app.example.test";
const nonce = "native-apple-request-nonce";
const digest = async (value: string) =>
  Buffer.from(
    await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)),
  ).toString("hex");

async function fixture() {
  const { publicKey, privateKey } = await generateKeyPair("RS256");
  const jwk = await exportJWK(publicKey);
  vi.stubGlobal(
    "fetch",
    vi.fn(async (input: string | URL | Request) => {
      const url = input instanceof Request ? input.url : String(input);
      expect(url).toBe("https://appleid.apple.com/auth/keys");
      return Response.json({
        keys: [{ ...jwk, kid: "fixture", alg: "RS256" }],
      });
    }),
  );
  const auth = await authentication(origin, {
    APPLE_CLIENT_ID: "ie.margaret.app.auth",
    APPLE_CLIENT_SECRET: "test-only-secret",
  });
  const token = async (
    claims: Record<string, unknown> = {},
    key = privateKey,
  ) =>
    new SignJWT({
      iss: "https://appleid.apple.com",
      sub: "apple-native-owner",
      aud: "ie.margaret.app",
      iat: Math.floor(Date.now() / 1000),
      exp: Math.floor(Date.now() / 1000) + 300,
      email: "owner@privaterelay.appleid.com",
      email_verified: "true",
      nonce: await digest(nonce),
      ...claims,
    })
      .setProtectedHeader({ alg: "RS256", kid: "fixture" })
      .sign(key);
  let attempt = 0;
  const signIn = (value: string, requestNonce = nonce) =>
    auth.service.handler(
      new Request(origin + "/auth/sign-in/social", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "cf-connecting-ip": `192.0.2.${++attempt}`,
        },
        body: JSON.stringify({
          provider: "apple",
          idToken: { token: value, nonce: requestNonce },
        }),
      }),
    );
  return { auth, token, signIn };
}

afterEach(() => vi.unstubAllGlobals());

describe("native Apple identity verification", () => {
  it("creates a bearer session directly from a signed native identity and retains the web audience", async () => {
    const { auth, token, signIn } = await fixture();
    try {
      for (const audience of ["ie.margaret.app", "ie.margaret.app.auth"]) {
        const response = await signIn(await token({ aud: audience }));
        expect(response.status).toBe(200);
        expect(response.headers.get("Location")).toBeNull();
        const result = z
          .object({
            redirect: z.literal(false),
            token: z.string().min(1),
            user: z.object({
              id: z.string(),
              email: z.literal("owner@privaterelay.appleid.com"),
            }),
          })
          .parse(await response.json());
        expect(
          await auth.service.authenticate(
            new Request(origin, {
              headers: { Authorization: `Bearer ${result.token}` },
            }),
          ),
        ).toBe(result.user.id);
      }
      expect(auth.database.prepare("SELECT * FROM user").all()).toHaveLength(1);
    } finally {
      auth.close();
    }
  });

  it("rejects wrong app, issuer, nonce, expiry and signature without creating sessions", async () => {
    const { auth, token, signIn } = await fixture();
    try {
      const otherKey = await generateKeyPair("RS256");
      const invalid = [
        await token({ aud: "another.application" }),
        await token({ iss: "https://other.example.test" }),
        await token({ nonce: "different-request" }),
        await token({ nonce: undefined }),
        await token({ exp: Math.floor(Date.now() / 1000) - 120 }),
        await token({}, otherKey.privateKey),
        "not-an-identity-token",
      ];
      for (const value of invalid) {
        expect((await signIn(value)).status).toBe(401);
      }
      expect((await signIn(await token(), "another-request")).status).toBe(401);
      expect(auth.database.prepare("SELECT * FROM session").all()).toHaveLength(
        0,
      );
      expect(auth.database.prepare("SELECT * FROM user").all()).toHaveLength(0);
    } finally {
      auth.close();
    }
  });
});
