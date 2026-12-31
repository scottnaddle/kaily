# ko-autocorrect-proxy

Cloudflare Workers security proxy for HAIly (`KoAutocorrectKeyboard`). It verifies
legacy beta tokens, static proxy tokens, RevenueCat tokens, and HMAC-SHA256 JWT
session tokens; enforces plan-aware fair-use quota in Cloudflare KV; filters
trivial replies; and calls Gemini 3.5 Flash-Lite (or Anthropic as a selectable
fallback) with a server-side key. User text is never logged.

## Pricing and quota

> Not used by default app builds: HAILY is free and BYOK, and the client subscription code is behind the disabled `HAILY_SUBSCRIPTIONS` flag (iOS). This Worker is kept for self-hosters and reference.

- Free: on-device Apple Intelligence + BYOK.
- Managed Subscription (`간편구독`):
  - 7-day free trial, 1 per device, 50 requests/day (350/month).
  - Pro Monthly: `$1.99 / 월 (₩2,900)`, product ID `com.moodlelab.koautocorrectkeyboard.pro.monthly`.
  - Pro Yearly: `$14.99 / 년 (₩22,000)`, product ID `com.moodlelab.koautocorrectkeyboard.pro.yearly`.
  - Pro fair-use: 150 requests/day, 3,000 requests/month.

## Endpoints

| Method | Path | Auth | Purpose |
| --- | --- | --- | --- |
| `GET` | `/health` | None | Health check + active model |
| `GET` | `/v1/usage` | Bearer token | Plan, expiry, daily/monthly usage |
| `POST` | `/v1/correct` | Bearer token | Correct `{ "text": "...", "manual": false }` |
| `POST` | `/v1/transform` | Bearer token | Style/translate transform |
| `POST` | `/v1/auth/trial` | None | Start or resume a 7-day trial `{ "deviceId": "<uuid>" }` |
| `POST` | `/v1/auth/apple` | None | Exchange StoreKit JWS `{ "signedTransactionInfo": "<JWS>" }` |
| `POST` | `/v1/webhooks/apple` | Apple JWS | App Store Server Notifications V2 scaffold |
| `GET` | `/privacy` | None | Public Korean privacy policy page |
| `GET` | `/terms` | None | Public Korean terms page |
| `GET` | `/support` | None | Public Korean support page |

Authenticated requests accept:

- HMAC-SHA256 JWT session tokens issued by `/v1/auth/trial` or `/v1/auth/apple` (`JWT_SECRET`)
- Legacy beta/subscription HMAC token: `sub_<userId>.<hmacSha256Hex>` (`plan: "legacy"`)
- Static proxy tokens: `PROXY_AUTH_TOKEN` / comma-separated `PROXY_AUTH_TOKENS` (`plan: "legacy"`)
- RevenueCat proxy token: `rc_<appUserId>` (requires `REVENUECAT_SECRET_KEY`, `plan: "legacy"`)

## Setup

```bash
cd backend
npm install
```

### 1. Create the KV namespace

```bash
npx wrangler kv namespace create QUOTA_KV
```

Copy the returned `id` into `wrangler.toml` (replace
`REPLACE_WITH_KV_NAMESPACE_ID`).

### 2. Configure secrets

```bash
npx wrangler secret put GEMINI_API_KEY
npx wrangler secret put JWT_SECRET
# Optional fallback provider
npx wrangler secret put ANTHROPIC_API_KEY
npx wrangler secret put BETA_TOKEN_SECRET
# Optional: enable RevenueCat subscriber verification
npx wrangler secret put REVENUECAT_SECRET_KEY
# Optional static tokens for existing clients
npx wrangler secret put PROXY_AUTH_TOKEN
# Optional: comma-separated review demo codes (30 requests/day per code)
npx wrangler secret put REVIEW_DEMO_CODES
# Production Apple JWS verification
npx wrangler secret put APPLE_JWS_PUBLIC_KEY
```

`LLM_PROVIDER` may be `"gemini"` or `"anthropic"`. When unset, the Worker prefers
Gemini if `GEMINI_API_KEY` is present, otherwise Anthropic if `ANTHROPIC_API_KEY`
is present. Optional `GEMINI_MODEL` defaults to `gemini-3.5-flash-lite`.

`JWT_SECRET` signs trial (7-day) and Pro (72-hour) session tokens with Web Crypto
HMAC-SHA256. No extra npm JWT library is used.

Apple JWS verification:

- Production: StoreKit 2 `x5c` chains are verified with WebCrypto and a minimal
  DER/X.509 parser pinned to Apple Root CA - G3 (`APPLE_BUNDLE_ID` defaults to
  `com.moodlelab.koautocorrectkeyboard`). Both App Store Server Notifications V2
  outer and inner JWS payloads are verified.
- Optional PEM override: set `APPLE_JWS_PUBLIC_KEY` (SPKI PEM) to verify ES256
  JWS with a single public key instead of the certificate chain.
- Test/dev: `APPLE_ALLOW_UNVERIFIED_DEV_JWS=true` allows structural parsing only
  for JWS without `x5c`. Forged or malformed JWS is never silently accepted.

### 3. Deploy

```bash
npx wrangler deploy
```

The default worker hostname is `https://ko-autocorrect-proxy.scottnaddle.workers.dev`.

## Generate a beta token

Use the same `BETA_TOKEN_SECRET` configured on the Worker:

```bash
node --input-type=module -e '
const userId = process.argv[1];
const secret = process.env.BETA_TOKEN_SECRET;
const enc = new TextEncoder();
const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
const sig = await crypto.subtle.sign("HMAC", key, enc.encode(`sub_${userId}`));
const hex = [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, "0")).join("");
console.log(`sub_${userId}.${hex}`);
' beta-user-1
```

In the apps, start a 7-day trial or paste a generated token as the "간편 구독"
subscription token and keep the proxy base URL as
`https://ko-autocorrect-proxy.scottnaddle.workers.dev`
(or point it to a local `wrangler dev` URL during development).

## Local development

```bash
npm run dev
```

Create `.dev.vars` (gitignored) for local secrets:

```dotenv
GEMINI_API_KEY=...
JWT_SECRET=local-jwt-secret
LLM_PROVIDER=gemini
# ANTHROPIC_API_KEY=sk-ant-...
BETA_TOKEN_SECRET=local-secret
APPLE_ALLOW_UNVERIFIED_DEV_JWS=true
# REVENUECAT_SECRET_KEY=...
```

## Tests and typecheck

```bash
npm test
npm run typecheck
```

## Privacy and quota

- Request/corrected text is never logged. Only anonymous metadata is emitted:
  `{ event: "correct", status, latencyMs, inputTokens, outputTokens, skipped }`.
- Defaults: 20 requests/minute burst, Pro 150 requests/day and 3,000 requests/month.
- Trial: 50 requests/day and 350 requests/month.
- Quota keys are scoped per authenticated subject (`sub`) and use UTC+9 (KST)
  day/month/minute buckets in `QUOTA_KV`.
- Trivial replies (`ㅋㅋㅋ`, `응`, etc.) are skipped unless `manual: true`, and
  skipped requests do not consume quota or call the LLM.
