import type { DatabaseSync } from "node:sqlite";
import type { D1Database } from "@cloudflare/workers-types";
import { betterAuth } from "better-auth";
import { bearer, emailOTP } from "better-auth/plugins";

export interface AuthConfig {
  database: DatabaseSync | D1Database;
  origin: string;
  secret: string;
  env: Record<string, string | undefined>;
  sendCode: (email: string, code: string) => Promise<void>;
}
export function createAuth(config: AuthConfig) {
  if (config.secret.length < 32) {
    throw new Error("Authentication secret is missing");
  }
  const credentials = (name: string) => {
    const clientId = config.env[`${name}_CLIENT_ID`];
    const clientSecret = config.env[`${name}_CLIENT_SECRET`];
    return clientId && clientSecret ? { clientId, clientSecret } : undefined;
  };
  const apple = credentials("APPLE"),
    google = credentials("LOGIN_GOOGLE"),
    microsoft = credentials("MICROSOFT");
  return betterAuth({
    appName: "Margaret",
    baseURL: config.origin,
    basePath: "/auth",
    // This unused dependency endpoint checks sign-in codes with a non-atomic attempt counter.
    // Normal email sign-in uses atomic consumption; reject the check before HTTP routing.
    disabledPaths: ["/email-otp/check-verification-otp"],
    secret: config.secret,
    database: config.database,
    trustedOrigins: [config.origin, "https://appleid.apple.com"],
    logger: { disabled: true },
    socialProviders: {
      ...(apple
        ? { apple: { ...apple, audience: [apple.clientId, "ie.margaret.app"] } }
        : {}),
      ...(google ? { google } : {}),
      ...(microsoft ? { microsoft: { ...microsoft, tenantId: "common" } } : {}),
    },
    // Never merge an enterprise identity into another account using its mutable email.
    account: { accountLinking: { enabled: false }, encryptOAuthTokens: true },
    session: {
      expiresIn: 60 * 60 * 24 * 7,
      updateAge: 60 * 60 * 24,
      cookieCache: { enabled: false },
    },
    rateLimit: { enabled: true, storage: "database", window: 60, max: 30 },
    advanced: {
      ipAddress: { ipAddressHeaders: ["cf-connecting-ip"] },
      // Apple returns via cross-site form POST; only the temporary state cookie needs None.
      ...(config.origin.startsWith("https://")
        ? {
            cookies: {
              state: { attributes: { sameSite: "none", secure: true } },
              oauth_state: { attributes: { sameSite: "none", secure: true } },
            },
          }
        : {}),
    },
    plugins: [
      {
        id: "await-email-delivery",
        // The library's default background helper swallows sender errors.
        // A requested sign-in email must complete or report failure to the caller.
        init() {
          return {
            context: {
              async runInBackgroundOrAwait(promise: Promise<unknown> | void) {
                return await promise;
              },
            },
          };
        },
      },
      bearer(),
      emailOTP({
        otpLength: 6,
        expiresIn: 300,
        allowedAttempts: 5,
        storeOTP: "hashed",
        async sendVerificationOTP({ email, otp, type }) {
          if (type !== "sign-in") {
            throw new Error("Unsupported verification purpose");
          }
          await config.sendCode(email, otp);
        },
      }),
    ],
  });
}
export type MargaretAuth = ReturnType<typeof createAuth>;
