import { afterEach, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { signBetaToken } from "../src/auth";
import type { Env, FetchLike } from "../src/env";
import { handleRequest } from "../src/index";
import { sha256Hex, verifyJwt } from "../src/jwt";
import {
  DEFAULT_APPLE_BUNDLE_ID,
  PRO_MONTHLY_PRODUCT_ID,
  PRO_YEARLY_PRODUCT_ID,
  TRIAL_ENDED_MESSAGE,
  TRIAL_IP_LIMIT_MESSAGE,
  TRIAL_NEW_PER_IP_PER_DAY,
  issueProToken,
  setAppleTrustedRootsForTesting,
  verifyAppleJws,
  type StoredSubscription,
  type TrustedRoot
} from "../src/subscription";
import {
  bytesToBase64,
  makeChain,
  signAppleJws,
  trustedRootForChain,
  type TestChain
} from "./helpers/x509Fixtures";

class InMemoryKV {
  readonly store = new Map<string, string>();
  readonly expirations = new Map<string, number>();

  async get(key: string): Promise<string | null> {
    const expiresAt = this.expirations.get(key);
    if (expiresAt !== undefined && expiresAt <= Date.now()) {
      this.store.delete(key);
      this.expirations.delete(key);
      return null;
    }
    return this.store.get(key) ?? null;
  }

  async put(
    key: string,
    value: string,
    options?: { expirationTtl?: number }
  ): Promise<void> {
    this.store.set(key, value);
    if (options?.expirationTtl !== undefined) {
      this.expirations.set(key, Date.now() + options.expirationTtl * 1000);
    } else {
      this.expirations.delete(key);
    }
  }

  async delete(key: string): Promise<void> {
    this.store.delete(key);
    this.expirations.delete(key);
  }

  async list(): Promise<{ keys: Array<{ name: string }>; list_complete: boolean }> {
    return {
      keys: Array.from(this.store.keys()).map((name) => ({ name })),
      list_complete: true
    };
  }
}

const JWT_SECRET = "test-jwt-secret";
const DEVICE_ID = "550e8400-e29b-41d4-a716-446655440000";
const OTHER_BUNDLE_ID = "com.other.application";

function makeEnv(kv: InMemoryKV, overrides: Partial<Env> = {}): Env {
  return {
    QUOTA_KV: kv as unknown as KVNamespace,
    ANTHROPIC_API_KEY: "test-anthropic-key",
    ANTHROPIC_MODEL: "claude-haiku-5-5",
    JWT_SECRET,
    APPLE_ALLOW_UNVERIFIED_DEV_JWS: "true",
    BETA_TOKEN_SECRET: "test-beta-secret",
    DAILY_LIMIT: "150",
    MONTHLY_LIMIT: "3000",
    ...overrides
  };
}

function verifiedAppleEnv(kv: InMemoryKV, overrides: Partial<Env> = {}): Env {
  return makeEnv(kv, {
    APPLE_ALLOW_UNVERIFIED_DEV_JWS: "false",
    APPLE_JWS_PUBLIC_KEY: undefined,
    ...overrides
  });
}

function jsonRequest(
  path: string,
  body: unknown,
  token?: string,
  extraHeaders?: Record<string, string>
): Request {
  const headers = new Headers({ "Content-Type": "application/json", ...extraHeaders });
  if (token) {
    headers.set("Authorization", `Bearer ${token}`);
  }
  return new Request(`https://proxy.example${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body)
  });
}

function toBase64Url(value: string): string {
  return btoa(value).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function fromBase64Url(value: string): Uint8Array {
  const padded = value.replace(/-/g, "+").replace(/_/g, "/");
  const padLength = (4 - (padded.length % 4)) % 4;
  const binary = atob(padded + "=".repeat(padLength));
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

function encodeJws(payload: Record<string, unknown>, signature = "c2ln"): string {
  const header = toBase64Url(JSON.stringify({ alg: "ES256", typ: "JWT" }));
  const body = toBase64Url(JSON.stringify(payload));
  return `${header}.${body}.${signature}`;
}

function tamperPayload(jws: string, mutate: (payload: Record<string, unknown>) => void): string {
  const [header, payloadPart, signature] = jws.split(".");
  const payload = JSON.parse(
    new TextDecoder().decode(fromBase64Url(payloadPart))
  ) as Record<string, unknown>;
  mutate(payload);
  return `${header}.${toBase64Url(JSON.stringify(payload))}.${signature}`;
}

function flipSignature(jws: string): string {
  const [header, payload, signature] = jws.split(".");
  const bytes = fromBase64Url(signature);
  bytes[0] ^= 0x01;
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  const flipped = btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
  return `${header}.${payload}.${flipped}`;
}

function anthropicOk(text = "오늘 날씨가 좋아요."): FetchLike {
  return async () =>
    new Response(
      JSON.stringify({
        content: [{ type: "text", text }],
        usage: { input_tokens: 4, output_tokens: 4 }
      }),
      { status: 200, headers: { "Content-Type": "application/json" } }
    );
}

let chain: TestChain;
let root: TrustedRoot;

beforeAll(async () => {
  chain = await makeChain();
  root = await trustedRootForChain(chain);
});

beforeEach(() => {
  setAppleTrustedRootsForTesting([root]);
});

afterEach(() => {
  setAppleTrustedRootsForTesting(null);
});

describe("POST /v1/auth/trial", () => {
  it("rejects invalid or empty device IDs", async () => {
    const env = makeEnv(new InMemoryKV());
    for (const deviceId of ["", "not-a-uuid", "123", null]) {
      const response = await handleRequest(
        jsonRequest("/v1/auth/trial", { deviceId }),
        env,
        anthropicOk()
      );
      expect(response.status).toBe(400);
    }
  });

  it("issues a 7-day trial JWT and reissues the remaining window", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const first = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: DEVICE_ID }),
      env,
      anthropicOk()
    );
    expect(first.status).toBe(200);
    const firstBody = (await first.json()) as {
      token: string;
      plan: string;
      expiresAt: string;
      limits: { daily: number; monthly: number };
    };
    expect(firstBody.plan).toBe("trial");
    expect(firstBody.limits).toEqual({ daily: 50, monthly: 350 });
    const claims = await verifyJwt(firstBody.token, JWT_SECRET);
    expect(claims?.plan).toBe("trial");
    expect(claims?.dailyLimit).toBe(50);
    expect(claims?.monthlyLimit).toBe(350);
    const hash = await sha256Hex(DEVICE_ID.toLowerCase());
    expect(claims?.sub).toBe(`trial:${hash}`);
    expect(kv.store.has(`trial:${hash}`)).toBe(true);

    const second = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: DEVICE_ID }),
      env,
      anthropicOk()
    );
    expect(second.status).toBe(200);
    const secondBody = (await second.json()) as { expiresAt: string; token: string };
    expect(secondBody.expiresAt).toBe(firstBody.expiresAt);
    expect(secondBody.token.split(".")).toHaveLength(3);
  });

  it("returns 409 after the trial expires", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const hash = await sha256Hex(DEVICE_ID.toLowerCase());
    kv.store.set(
      `trial:${hash}`,
      JSON.stringify({ startedAt: Date.now() - 8 * 86400000, expiresAt: Date.now() - 1000 })
    );
    const response = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: DEVICE_ID }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(409);
    expect(await response.json()).toEqual({ error: TRIAL_ENDED_MESSAGE });
  });

  it("limits new trials per IP per UTC day without blocking existing device refresh", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const ipHeaders = { "CF-Connecting-IP": "203.0.113.7" };
    const deviceIds = [
      "550e8400-e29b-41d4-a716-446655440001",
      "550e8400-e29b-41d4-a716-446655440002",
      "550e8400-e29b-41d4-a716-446655440003",
      "550e8400-e29b-41d4-a716-446655440004",
      "550e8400-e29b-41d4-a716-446655440005",
      "550e8400-e29b-41d4-a716-446655440006",
      "550e8400-e29b-41d4-a716-446655440007"
    ];

    for (let index = 0; index < TRIAL_NEW_PER_IP_PER_DAY; index += 1) {
      const response = await handleRequest(
        jsonRequest("/v1/auth/trial", { deviceId: deviceIds[index] }, undefined, ipHeaders),
        env,
        anthropicOk()
      );
      expect(response.status).toBe(200);
    }

    const blocked = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: deviceIds[5] }, undefined, ipHeaders),
      env,
      anthropicOk()
    );
    expect(blocked.status).toBe(429);
    expect(await blocked.json()).toEqual({ error: TRIAL_IP_LIMIT_MESSAGE });

    const refreshExisting = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: deviceIds[0] }, undefined, ipHeaders),
      env,
      anthropicOk()
    );
    expect(refreshExisting.status).toBe(200);

    const otherIp = await handleRequest(
      jsonRequest(
        "/v1/auth/trial",
        { deviceId: deviceIds[6] },
        undefined,
        { "CF-Connecting-IP": "203.0.113.8" }
      ),
      env,
      anthropicOk()
    );
    expect(otherIp.status).toBe(200);

    const day = new Date().toISOString().slice(0, 10);
    const ipKey = `trialip:${day}:${await sha256Hex("trial-ip:203.0.113.7")}`;
    expect(kv.store.get(ipKey)).toBe(String(TRIAL_NEW_PER_IP_PER_DAY));
    const expiration = kv.expirations.get(ipKey);
    expect(expiration).toBeDefined();
    const remainingMs = (expiration ?? 0) - Date.now();
    expect(remainingMs).toBeGreaterThan(172800 * 1000 - 10000);
    expect(remainingMs).toBeLessThanOrEqual(172800 * 1000);
  });

  it("falls back to the first X-Forwarded-For address for the IP bucket", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const headers = { "X-Forwarded-For": "198.51.100.4, 10.0.0.1" };
    const response = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: DEVICE_ID }, undefined, headers),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    const day = new Date().toISOString().slice(0, 10);
    const ipKey = `trialip:${day}:${await sha256Hex("trial-ip:198.51.100.4")}`;
    expect(kv.store.get(ipKey)).toBe("1");
  });
});

describe("trial quota and usage", () => {
  it("enforces 50 requests/day for trial JWTs and reports plan-aware usage", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const trial = await handleRequest(
      jsonRequest("/v1/auth/trial", { deviceId: DEVICE_ID }),
      env,
      anthropicOk()
    );
    const { token } = (await trial.json()) as { token: string };

    const usage = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: `Bearer ${token}` }
      }),
      env,
      anthropicOk()
    );
    expect(usage.status).toBe(200);
    const usageBody = (await usage.json()) as {
      plan: string;
      daily: { used: number; limit: number };
      monthly: { used: number; limit: number };
      dailyLimit: number;
      monthlyLimit: number;
    };
    expect(usageBody.plan).toBe("trial");
    expect(usageBody.daily).toEqual({ used: 0, limit: 50 });
    expect(usageBody.monthly.limit).toBe(350);
    expect(usageBody.dailyLimit).toBe(50);
    expect(usageBody.monthlyLimit).toBe(350);

    const hash = await sha256Hex(DEVICE_ID.toLowerCase());
    const now = new Date();
    const kst = new Date(now.getTime() + 9 * 60 * 60 * 1000);
    const day = `${kst.getUTCFullYear()}-${String(kst.getUTCMonth() + 1).padStart(2, "0")}-${String(kst.getUTCDate()).padStart(2, "0")}`;
    kv.store.set(`quota:daily:trial:${hash}:${day}`, "50");

    const blocked = await handleRequest(
      jsonRequest("/v1/correct", { text: "오늘 날씨가 좋아요." }, token),
      env,
      anthropicOk()
    );
    expect(blocked.status).toBe(429);
  });
});

describe("POST /v1/auth/apple (dev mode)", () => {
  const future = Date.now() + 30 * 86400000;

  it("accepts a structurally valid monthly transaction in dev mode", async () => {
    const kv = new InMemoryKV();
    const env = makeEnv(kv);
    const jws = encodeJws({
      originalTransactionId: "1000001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresDate: future,
      bundleId: DEFAULT_APPLE_BUNDLE_ID
    });
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as {
      token: string;
      plan: string;
      limits: { daily: number; monthly: number };
    };
    expect(body.plan).toBe("pro");
    expect(body.limits).toEqual({ daily: 150, monthly: 3000 });
    const claims = await verifyJwt(body.token, JWT_SECRET);
    expect(claims?.plan).toBe("pro");
    expect(claims?.sub).toBe("1000001");
    expect(kv.store.has("sub:1000001")).toBe(true);
  });

  it("accepts the yearly product ID", async () => {
    const env = makeEnv(new InMemoryKV());
    const jws = encodeJws({
      originalTransactionId: "1000002",
      productId: PRO_YEARLY_PRODUCT_ID,
      expiresDate: future,
      bundleId: DEFAULT_APPLE_BUNDLE_ID
    });
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
  });

  it("rejects unknown products, expiry, and revocation", async () => {
    const env = makeEnv(new InMemoryKV());
    const cases = [
      encodeJws({
        originalTransactionId: "1",
        productId: "com.other.product",
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID
      }),
      encodeJws({
        originalTransactionId: "2",
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: Date.now() - 1000,
        bundleId: DEFAULT_APPLE_BUNDLE_ID
      }),
      encodeJws({
        originalTransactionId: "3",
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID,
        revocationDate: Date.now()
      }),
      "not-a-jws"
    ];
    for (const signedTransactionInfo of cases) {
      const response = await handleRequest(
        jsonRequest("/v1/auth/apple", { signedTransactionInfo }),
        env,
        anthropicOk()
      );
      expect(response.status).toBeGreaterThanOrEqual(400);
    }
  });

  it("returns 401 when a JWS has no x5c and dev bypass is off", async () => {
    const env = makeEnv(new InMemoryKV(), {
      APPLE_ALLOW_UNVERIFIED_DEV_JWS: "false",
      APPLE_JWS_PUBLIC_KEY: undefined
    });
    const jws = encodeJws({
      originalTransactionId: "1000001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresDate: future
    });
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });

  it("rejects forged JWS when a public key is configured", async () => {
    const keyPair = (await crypto.subtle.generateKey(
      { name: "ECDSA", namedCurve: "P-256" },
      true,
      ["sign", "verify"]
    )) as CryptoKeyPair;
    const spki = (await crypto.subtle.exportKey("spki", keyPair.publicKey)) as ArrayBuffer;
    const pemBody = btoa(String.fromCharCode(...new Uint8Array(spki)));
    const pem = `-----BEGIN PUBLIC KEY-----\n${pemBody}\n-----END PUBLIC KEY-----`;
    const env = makeEnv(new InMemoryKV(), {
      APPLE_ALLOW_UNVERIFIED_DEV_JWS: "false",
      APPLE_JWS_PUBLIC_KEY: pem
    });
    const jws = encodeJws({
      originalTransactionId: "1000001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresDate: future
    });
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });
});

describe("Apple x5c chain verification", () => {
  const future = Date.now() + 30 * 86400000;

  function transactionPayload(
    originalTransactionId: string,
    overrides: Record<string, unknown> = {}
  ): Record<string, unknown> {
    return {
      originalTransactionId,
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresDate: future,
      bundleId: DEFAULT_APPLE_BUNDLE_ID,
      environment: "Production",
      ...overrides
    };
  }

  it("accepts valid 2-cert and 3-cert chains directly and through /v1/auth/apple", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);

    const twoCert = await signAppleJws(transactionPayload("2000001"), chain, {
      includeRoot: false
    });
    const direct = await verifyAppleJws(twoCert, env);
    expect(direct.ok).toBe(true);

    const twoCertResponse = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: twoCert }),
      env,
      anthropicOk()
    );
    expect(twoCertResponse.status).toBe(200);
    const stored = JSON.parse(kv.store.get("sub:2000001") ?? "{}") as StoredSubscription;
    expect(stored.status).toBe("active");
    expect(stored.environment).toBe("Production");
    expect(stored.bundleId).toBe(DEFAULT_APPLE_BUNDLE_ID);
    expect(stored.lastNotificationType).toBe("CLIENT_ACTIVATE");
    expect(typeof stored.updatedAt).toBe("number");

    const threeCert = await signAppleJws(transactionPayload("2000002"), chain, {
      includeRoot: true
    });
    const threeCertResponse = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: threeCert }),
      env,
      anthropicOk()
    );
    expect(threeCertResponse.status).toBe(200);
  });

  it("accepts Sandbox and Production and defaults a missing environment to Production", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);

    const sandbox = await signAppleJws(
      transactionPayload("2100001", { environment: "Sandbox" }),
      chain
    );
    const production = await signAppleJws(
      transactionPayload("2100002", { environment: "Production" }),
      chain
    );
    const missing = await signAppleJws(
      transactionPayload("2100003", { environment: undefined }),
      chain
    );

    for (const signed of [sandbox, production, missing]) {
      const response = await handleRequest(
        jsonRequest("/v1/auth/apple", { signedTransactionInfo: signed }),
        env,
        anthropicOk()
      );
      expect(response.status).toBe(200);
    }
    const sandboxStored = JSON.parse(kv.store.get("sub:2100001") ?? "{}") as StoredSubscription;
    const productionStored = JSON.parse(kv.store.get("sub:2100002") ?? "{}") as StoredSubscription;
    const missingStored = JSON.parse(kv.store.get("sub:2100003") ?? "{}") as StoredSubscription;
    expect(sandboxStored.environment).toBe("Sandbox");
    expect(productionStored.environment).toBe("Production");
    expect(missingStored.environment).toBe("Production");
  });

  it("rejects a chain signed by an untrusted root", async () => {
    const otherChain = await makeChain();
    const otherRoot = await trustedRootForChain(otherChain);
    setAppleTrustedRootsForTesting([otherRoot]);
    const env = verifiedAppleEnv(new InMemoryKV());
    const jws = await signAppleJws(transactionPayload("2200001"), chain);

    const direct = await verifyAppleJws(jws, env);
    expect(direct.ok).toBe(false);
    if (!direct.ok) {
      expect(direct.status).toBe(401);
    }
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });

  it("rejects a third cert whose fingerprint does not match the trusted root", async () => {
    setAppleTrustedRootsForTesting([
      { spki: chain.rootSpki, certSha256Hex: "00".repeat(32) }
    ]);
    const env = verifiedAppleEnv(new InMemoryKV());
    const jws = await signAppleJws(transactionPayload("2200002"), chain, {
      includeRoot: true
    });
    const direct = await verifyAppleJws(jws, env);
    expect(direct.ok).toBe(false);
    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: jws }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });

  it("rejects tampered payloads and flipped signature bytes", async () => {
    const env = verifiedAppleEnv(new InMemoryKV());
    const jws = await signAppleJws(transactionPayload("2300001"), chain);

    const tamperedPayload = tamperPayload(jws, (payload) => {
      payload.expiresDate = Date.now() + 999 * 86400000;
    });
    const payloadResult = await verifyAppleJws(tamperedPayload, env);
    expect(payloadResult.ok).toBe(false);

    const flippedSignature = flipSignature(jws);
    const signatureResult = await verifyAppleJws(flippedSignature, env);
    expect(signatureResult.ok).toBe(false);
    if (!signatureResult.ok) {
      expect(signatureResult.status).toBe(401);
    }

    const response = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: tamperedPayload }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });

  it("rejects an expired leaf cert and a not-yet-valid intermediate cert", async () => {
    const expiredChain = await makeChain({
      leafNotBefore: new Date(Date.now() - 2 * 86400000),
      leafNotAfter: new Date(Date.now() - 3600000)
    });
    setAppleTrustedRootsForTesting([await trustedRootForChain(expiredChain)]);
    const env = verifiedAppleEnv(new InMemoryKV());
    const expiredJws = await signAppleJws(transactionPayload("2400001"), expiredChain);
    const expiredResult = await verifyAppleJws(expiredJws, env);
    expect(expiredResult.ok).toBe(false);
    const expiredResponse = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: expiredJws }),
      env,
      anthropicOk()
    );
    expect(expiredResponse.status).toBe(401);

    const futureChain = await makeChain({
      interNotBefore: new Date(Date.now() + 86400000),
      interNotAfter: new Date(Date.now() + 2 * 86400000)
    });
    setAppleTrustedRootsForTesting([await trustedRootForChain(futureChain)]);
    const futureJws = await signAppleJws(transactionPayload("2400002"), futureChain);
    const futureResult = await verifyAppleJws(futureJws, env);
    expect(futureResult.ok).toBe(false);
  });

  it("rejects non-ES256 alg headers and x5c chains with fewer than two certs", async () => {
    const env = verifiedAppleEnv(new InMemoryKV());
    const wrongAlg = await signAppleJws(transactionPayload("2500001"), chain, {
      alg: "ES384"
    });
    const algResult = await verifyAppleJws(wrongAlg, env);
    expect(algResult.ok).toBe(false);
    if (!algResult.ok) {
      expect(algResult.status).toBe(401);
    }

    const oneCert = await signAppleJws(transactionPayload("2500002"), chain, {
      x5c: [bytesToBase64(chain.leafDer)]
    });
    const oneCertResult = await verifyAppleJws(oneCert, env);
    expect(oneCertResult.ok).toBe(false);
    if (!oneCertResult.ok) {
      expect(oneCertResult.status).toBe(401);
    }

    const tooMany = await signAppleJws(transactionPayload("2500003"), chain, {
      x5c: ["aaaa", "bbbb", "cccc", "dddd"]
    });
    const manyResult = await verifyAppleJws(tooMany, env);
    expect(manyResult.ok).toBe(false);
  });

  it("requires Apple marker extensions by default and can relax them in tests", async () => {
    const markerlessChain = await makeChain({ includeAppleMarkers: false });
    setAppleTrustedRootsForTesting([await trustedRootForChain(markerlessChain)]);
    const env = verifiedAppleEnv(new InMemoryKV());
    const jws = await signAppleJws(transactionPayload("2600001"), markerlessChain);

    const strictResult = await verifyAppleJws(jws, env);
    expect(strictResult.ok).toBe(false);
    const relaxedResult = await verifyAppleJws(jws, env, {
      requireAppleMarkers: false
    });
    expect(relaxedResult.ok).toBe(true);
  });

  it("validates bundleId, productId, revocation, expiry, and environment", async () => {
    const env = verifiedAppleEnv(new InMemoryKV());
    const cases: Array<{ payload: Record<string, unknown>; status: number }> = [
      {
        payload: transactionPayload("2700001", { bundleId: OTHER_BUNDLE_ID }),
        status: 400
      },
      {
        payload: transactionPayload("2700002", { bundleId: undefined }),
        status: 400
      },
      {
        payload: transactionPayload("2700003", { productId: "com.other.product" }),
        status: 400
      },
      {
        payload: transactionPayload("2700004", { revocationDate: Date.now() }),
        status: 401
      },
      {
        payload: transactionPayload("2700005", { expiresDate: Date.now() - 1000 }),
        status: 401
      },
      {
        payload: transactionPayload("2700006", { environment: "Staging" }),
        status: 400
      }
    ];

    for (const testCase of cases) {
      const signed = await signAppleJws(testCase.payload, chain);
      const response = await handleRequest(
        jsonRequest("/v1/auth/apple", { signedTransactionInfo: signed }),
        env,
        anthropicOk()
      );
      expect(response.status).toBe(testCase.status);
    }
  });
});

describe("POST /v1/webhooks/apple", () => {
  const future = Date.now() + 30 * 86400000;

  async function signedWebhook(
    notificationType: string,
    options: {
      subtype?: string;
      originalTransactionId?: string;
      innerOverrides?: Record<string, unknown>;
      outerOverrides?: Record<string, unknown>;
      innerTamper?: (payload: Record<string, unknown>) => void;
      includeRoot?: boolean;
    } = {}
  ): Promise<{ signedPayload: string; innerJws: string }> {
    const originalTransactionId = options.originalTransactionId ?? "3000001";
    const innerJws = await signAppleJws(
      {
        originalTransactionId,
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID,
        environment: "Sandbox",
        ...options.innerOverrides
      },
      chain,
      { includeRoot: options.includeRoot }
    );
    const finalInnerJws = options.innerTamper
      ? tamperPayload(innerJws, options.innerTamper)
      : innerJws;
    const signedPayload = await signAppleJws(
      {
        notificationType,
        ...(options.subtype ? { subtype: options.subtype } : {}),
        signedDate: Date.now(),
        data: {
          bundleId: DEFAULT_APPLE_BUNDLE_ID,
          environment: "Sandbox",
          signedTransactionInfo: finalInnerJws
        },
        ...options.outerOverrides
      },
      chain,
      { includeRoot: options.includeRoot }
    );
    return { signedPayload, innerJws: finalInnerJws };
  }

  it("maps every V2 notification type to the right status and stores metadata", async () => {
    const cases: Array<{
      type: string;
      subtype?: string;
      expected: StoredSubscription["status"];
    }> = [
      { type: "SUBSCRIBED", expected: "active" },
      { type: "DID_RENEW", expected: "active" },
      { type: "OFFER_REDEEMED", expected: "active" },
      { type: "DID_FAIL_TO_RENEW", subtype: "GRACE_PERIOD", expected: "grace" },
      { type: "DID_FAIL_TO_RENEW", expected: "expired" },
      { type: "EXPIRED", expected: "expired" },
      { type: "GRACE_PERIOD_EXPIRED", expected: "expired" },
      { type: "REFUND", expected: "revoked" },
      { type: "REVOKE", expected: "revoked" }
    ];

    for (let index = 0; index < cases.length; index += 1) {
      const testCase = cases[index];
      const kv = new InMemoryKV();
      const env = verifiedAppleEnv(kv);
      const originalTransactionId = `310000${index}`;
      const { signedPayload } = await signedWebhook(testCase.type, {
        subtype: testCase.subtype,
        originalTransactionId
      });
      const startedAt = Date.now();
      const response = await handleRequest(
        jsonRequest("/v1/webhooks/apple", { signedPayload }),
        env,
        anthropicOk()
      );
      expect(response.status).toBe(200);
      const stored = JSON.parse(
        kv.store.get(`sub:${originalTransactionId}`) ?? "{}"
      ) as StoredSubscription;
      expect(stored.status).toBe(testCase.expected);
      expect(stored.environment).toBe("Sandbox");
      expect(stored.lastNotificationType).toBe(testCase.type);
      expect(stored.lastNotificationSubtype).toBe(testCase.subtype);
      expect(typeof stored.updatedAt).toBe("number");
      expect(stored.updatedAt).toBeGreaterThanOrEqual(startedAt);
      expect(stored.updatedAt).toBeLessThanOrEqual(Date.now());
      expect(stored.productId).toBe(PRO_MONTHLY_PRODUCT_ID);
    }
  });

  it("keeps status unchanged but records metadata for non-entitlement notifications", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const existing: StoredSubscription = {
      originalTransactionId: "3200001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresAt: future,
      status: "active",
      bundleId: DEFAULT_APPLE_BUNDLE_ID,
      environment: "Sandbox",
      updatedAt: 1000,
      lastNotificationType: "SUBSCRIBED"
    };
    kv.store.set("sub:3200001", JSON.stringify(existing));

    const { signedPayload } = await signedWebhook("DID_CHANGE_RENEWAL_STATUS", {
      originalTransactionId: "3200001"
    });
    const response = await handleRequest(
      jsonRequest("/v1/webhooks/apple", { signedPayload }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    const stored = JSON.parse(kv.store.get("sub:3200001") ?? "{}") as StoredSubscription;
    expect(stored.status).toBe("active");
    expect(stored.lastNotificationType).toBe("DID_CHANGE_RENEWAL_STATUS");
    expect(stored.updatedAt).toBeGreaterThan(1000);
  });

  it("ignores webhooks for another bundleId with a 200 response", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const { signedPayload } = await signedWebhook("DID_RENEW", {
      originalTransactionId: "3300001",
      outerOverrides: {
        data: {
          bundleId: OTHER_BUNDLE_ID,
          environment: "Sandbox",
          signedTransactionInfo: await signAppleJws(
            {
              originalTransactionId: "3300001",
              productId: PRO_MONTHLY_PRODUCT_ID,
              expiresDate: future,
              bundleId: OTHER_BUNDLE_ID,
              environment: "Sandbox"
            },
            chain
          )
        }
      }
    });
    const response = await handleRequest(
      jsonRequest("/v1/webhooks/apple", { signedPayload }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ ok: true, ignored: true });
    expect(kv.store.has("sub:3300001")).toBe(false);
  });

  it("rejects a tampered inner signedTransactionInfo and leaves KV unchanged", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const existingRaw = JSON.stringify({
      originalTransactionId: "3400001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresAt: future,
      status: "active",
      bundleId: DEFAULT_APPLE_BUNDLE_ID,
      environment: "Sandbox",
      updatedAt: 1234
    } satisfies StoredSubscription);
    kv.store.set("sub:3400001", existingRaw);

    const { signedPayload } = await signedWebhook("REFUND", {
      originalTransactionId: "3400001",
      innerTamper: (payload) => {
        payload.productId = PRO_YEARLY_PRODUCT_ID;
      }
    });
    const response = await handleRequest(
      jsonRequest("/v1/webhooks/apple", { signedPayload }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
    expect(kv.store.get("sub:3400001")).toBe(existingRaw);
  });

  it("ignores an out-of-order notification with an older signedDate", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const existingRaw = JSON.stringify({
      originalTransactionId: "3500001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresAt: future,
      status: "active",
      bundleId: DEFAULT_APPLE_BUNDLE_ID,
      environment: "Sandbox",
      updatedAt: 2000,
      lastNotificationType: "DID_RENEW",
      lastSignedDate: Date.now()
    } satisfies StoredSubscription);
    kv.store.set("sub:3500001", existingRaw);

    const inner = await signAppleJws(
      {
        originalTransactionId: "3500001",
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID,
        environment: "Sandbox"
      },
      chain
    );
    const signedPayload = await signAppleJws(
      {
        notificationType: "EXPIRED",
        signedDate: Date.now() - 86400000,
        data: {
          bundleId: DEFAULT_APPLE_BUNDLE_ID,
          environment: "Sandbox",
          signedTransactionInfo: inner
        }
      },
      chain
    );
    const response = await handleRequest(
      jsonRequest("/v1/webhooks/apple", { signedPayload }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    expect(kv.store.get("sub:3500001")).toBe(existingRaw);
  });
});

describe("Pro auth enforcement against stored subscription state", () => {
  const future = Date.now() + 30 * 86400000;

  it("rejects a Pro JWT after a REFUND webhook revokes the subscription", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const activeJws = await signAppleJws(
      {
        originalTransactionId: "4000001",
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID,
        environment: "Sandbox"
      },
      chain
    );
    const activation = await handleRequest(
      jsonRequest("/v1/auth/apple", { signedTransactionInfo: activeJws }),
      env,
      anthropicOk()
    );
    expect(activation.status).toBe(200);
    const { token } = (await activation.json()) as { token: string };

    const refundInner = await signAppleJws(
      {
        originalTransactionId: "4000001",
        productId: PRO_MONTHLY_PRODUCT_ID,
        expiresDate: future,
        bundleId: DEFAULT_APPLE_BUNDLE_ID,
        environment: "Sandbox"
      },
      chain
    );
    const signedPayload = await signAppleJws(
      {
        notificationType: "REFUND",
        signedDate: Date.now(),
        data: {
          bundleId: DEFAULT_APPLE_BUNDLE_ID,
          environment: "Sandbox",
          signedTransactionInfo: refundInner
        }
      },
      chain
    );
    const webhook = await handleRequest(
      jsonRequest("/v1/webhooks/apple", { signedPayload }),
      env,
      anthropicOk()
    );
    expect(webhook.status).toBe(200);

    const rejected = await handleRequest(
      jsonRequest("/v1/correct", { text: "오늘 날씨가 좋아요." }, token),
      env,
      anthropicOk()
    );
    expect(rejected.status).toBe(401);
  });

  it("rejects a Pro JWT when no StoredSubscription record exists", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const issued = await issueProToken(env, "4100001", Date.now());
    const response = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: `Bearer ${issued.token}` }
      }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(401);
  });

  it("allows a grace-period subscription until GRACE_PERIOD_EXPIRED arrives", async () => {
    const kv = new InMemoryKV();
    const env = verifiedAppleEnv(kv);
    const issued = await issueProToken(env, "4200001", Date.now());
    const graceRecord: StoredSubscription = {
      originalTransactionId: "4200001",
      productId: PRO_MONTHLY_PRODUCT_ID,
      expiresAt: Date.now() - 1000,
      status: "grace",
      bundleId: DEFAULT_APPLE_BUNDLE_ID,
      environment: "Sandbox",
      updatedAt: Date.now(),
      lastNotificationType: "DID_FAIL_TO_RENEW"
    };
    kv.store.set("sub:4200001", JSON.stringify(graceRecord));

    const allowed = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: `Bearer ${issued.token}` }
      }),
      env,
      anthropicOk()
    );
    expect(allowed.status).toBe(200);

    graceRecord.status = "expired";
    kv.store.set("sub:4200001", JSON.stringify(graceRecord));
    const rejected = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: `Bearer ${issued.token}` }
      }),
      env,
      anthropicOk()
    );
    expect(rejected.status).toBe(401);
  });
});

describe("legacy auth remains available", () => {
  it("accepts beta HMAC tokens as plan legacy", async () => {
    const env = makeEnv(new InMemoryKV());
    const token = await signBetaToken("legacy-user", "test-beta-secret");
    const response = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: `Bearer ${token}` }
      }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as { plan: string; dailyLimit: number };
    expect(body.plan).toBe("legacy");
    expect(body.dailyLimit).toBe(150);
  });

  it("accepts PROXY_AUTH_TOKEN as plan legacy", async () => {
    const env = makeEnv(new InMemoryKV(), { PROXY_AUTH_TOKEN: "static-legacy-token" });
    const response = await handleRequest(
      new Request("https://proxy.example/v1/usage", {
        headers: { Authorization: "Bearer static-legacy-token" }
      }),
      env,
      anthropicOk()
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as { plan: string };
    expect(body.plan).toBe("legacy");
  });
});
