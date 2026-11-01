# Cloudflare public-site deployment

Deployed 1 November 2026 to:

- Custom domain: https://margaret.khimba.ai
- Worker URL: https://margaret-site.stevenkearney.workers.dev
- Worker: `margaret-site`
- Active version: `b1714520-5a82-46d8-a6a3-2114b26c76a6`

This deployment publishes the marketing site, interactive sample calculator and pilot-status page. The hosted business workspace is not configured. `/api/*` returns 503 without accessing any database, OAuth connection or development account. `/app` redirects to `/workspace`. No local data or provider secrets were uploaded.

The Worker binds only static assets, sets security headers, hashes inline scripts for CSP and preserves the same policy for GET and HEAD. Architecture checks reject private infrastructure bindings in this public-site configuration.

## Verification

- Strict gate passed with Node 24.16: ESLint (zero warnings), formatting, dependency boundaries, guard regression fixtures, strict types, contract drift, 23 unit/integration tests, production builds and public-artifact inspection.
- Two Chrome end-to-end tests passed against the local business workflow.
- Dependency audit reported no known vulnerabilities.
- Cloudflare deployment and custom-domain attachment succeeded.
- Public DNS-over-HTTPS returned 104.21.23.254 and 172.67.214.191 for the custom hostname.
- HTTPS and certificate validation succeeded at the custom hostname using the public DNS address explicitly.
- Chrome verified the live page, calculator (€450.00 for three days at €150), pilot-status navigation and API denial, with no page errors. The browser used a temporary host-resolution override because this machine retained a negative DNS cache entry; TLS validation remained enabled.
- Normal system DNS resolution still returned “name not resolved” immediately after deployment. This is a remaining propagation/cache boundary, not a claim that the normal-resolver smoke passed.

## Repeatable commands

`npm run deploy:site` runs the complete check and local browser tests before publishing. Cloudflare credentials must exist in the caller's environment.

`npm run smoke:site` validates the custom domain using normal DNS. During propagation only, `MARGARET_SITE_RESOLVER=104.21.23.254 npm run smoke:site` preserves the hostname and TLS validation while overriding its address. Do not permanently pin Cloudflare edge addresses.

The API backend has a separate Worker and deployment receipt in [cloudflare-setup.md](cloudflare-setup.md). Its production storage is Cloudflare D1 plus private SQLite Durable Objects; live sign-in and provider verification remain release gates. The dated marketing evidence above does not establish application readiness.

The current authentication implementation and remaining provisioning steps are documented in [authentication.md](authentication.md). The earlier live marketing deployment above is unchanged.
