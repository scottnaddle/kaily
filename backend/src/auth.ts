import type { Env, FetchLike } from "./env";
import { looksLikeJwt, sha256Hex, verifyJwt } from "./jwt";
import {
  PRO_DAILY_LIMIT,
  PRO_MONTHLY_LIMIT,
  subscriptionKvKey,
  trialKvKey,
  type StoredSubscription,
  type TrialRecord
} from "./subscription";
import { DEFAULT_DAILY_LIMIT, DEFAULT_MONTHLY_LIMIT } from "./quota";
import {
  isConfiguredReviewDemoCode,
  isReviewDemoToken,
  REVIEW_DEMO_DAILY_LIMIT,
  REVIEW_DEMO_INVALID_MESSAGE,
  reviewDemoHash
} from "./reviewDemo";

export const AUTH_ERROR_MESSAGE =
  "구독 인증이 만료되었거나 토큰이 올바르지 않습니다.";

const RC_CACHE_TTL_SECONDS = 300;

export type AuthPlan = "legacy" | "trial" | "pro";

export interface AuthResult {
  ok: boolean;
  userId?: string;
  plan?: AuthPlan;
  dailyLimit?: number;
  monthlyLimit?: number;
  expiresAt?: number | null;
  isReviewDemo?: boolean;
  reviewCodeHash?: string;
  errorMessage?: string;
}

async function hmacSha256Hex(message: string, secret: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(message)
  );
  return Array.from(new Uint8Array(signature))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function constantTimeEqualHex(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let difference = 0;
  for (let index = 0; index < a.length; index += 1) {
    difference |= a.charCodeAt(index) ^ b.charCodeAt(index);
  }
  return difference === 0;
}

function isValidHex(value: string): boolean {
  return value.length > 0 && value.length % 2 === 0 && /^[0-9a-f]+$/.test(value);
}

export async function signBetaToken(userId: string, secret: string): Promise<string> {
  if (userId.length === 0) {
    throw new Error("userId must not be empty");
  }
  if (secret.length === 0) {
    throw new Error("secret must not be empty");
  }
  const payload = `sub_${userId}`;
  const signature = await hmacSha256Hex(payload, secret);
  return `${payload}.${signature}`;
}

async function verifyBetaToken(token: string, secret: string): Promise<string | null> {
  if (!token.startsWith("sub_")) {
    return null;
  }
  const separatorIndex = token.lastIndexOf(".");
  if (separatorIndex <= 4 || separatorIndex === token.length - 1) {
    return null;
  }
  const payload = token.slice(0, separatorIndex);
  const signature = token.slice(separatorIndex + 1);
  const userId = payload.slice(4);
  if (userId.length === 0 || !isValidHex(signature)) {
    return null;
  }
  const expected = await hmacSha256Hex(payload, secret);
  if (!constantTimeEqualHex(signature, expected)) {
    return null;
  }
  return userId;
}

interface RevenueCatEntitlement {
  expires_date?: string | null;
}

interface RevenueCatSubscriberResponse {
  subscriber?: {
    entitlements?: Record<string, RevenueCatEntitlement | undefined>;
  };
}

function hasActiveEntitlement(
  response: RevenueCatSubscriberResponse | null
): boolean {
  const entitlements = response?.subscriber?.entitlements;
  if (!entitlements) {
    return false;
  }
  for (const name of ["pro", "plus"]) {
    const entitlement = entitlements[name];
    if (!entitlement) {
      continue;
    }
    const expiresDate = entitlement.expires_date;
    if (expiresDate === null) {
      return true;
    }
    if (typeof expiresDate === "string") {
      const expiresAt = Date.parse(expiresDate);
      if (!Number.isNaN(expiresAt) && expiresAt > Date.now()) {
        return true;
      }
    }
  }
  return false;
}

async function verifyRevenueCatToken(
  token: string,
  env: Env,
  fetchImpl: FetchLike
): Promise<string | null> {
  const secretKey = env.REVENUECAT_SECRET_KEY;
  if (!secretKey) {
    return null;
  }
  const appUserId = token.slice(3);
  if (appUserId.length === 0) {
    return null;
  }

  const cacheKey = `rc_ent:${appUserId}`;
  const cached = await env.QUOTA_KV.get(cacheKey);
  if (cached) {
    return appUserId;
  }

  let response: Response;
  try {
    response = await fetchImpl(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(appUserId)}`,
      {
        method: "GET",
        headers: {
          Authorization: `Bearer ${secretKey}`,
          Accept: "application/json"
        }
      }
    );
  } catch {
    return null;
  }

  if (!response.ok) {
    return null;
  }

  let payload: RevenueCatSubscriberResponse | null = null;
  try {
    payload = (await response.json()) as RevenueCatSubscriberResponse;
  } catch {
    payload = null;
  }

  if (!hasActiveEntitlement(payload)) {
    return null;
  }

  await env.QUOTA_KV.put(cacheKey, "1", { expirationTtl: RC_CACHE_TTL_SECONDS });
  return appUserId;
}

function parsePositiveInt(raw: string | undefined, fallback: number): number {
  if (!raw) {
    return fallback;
  }
  const parsed = Number.parseInt(raw, 10);
  if (!Number.isFinite(parsed) || parsed <= 0) {
    return fallback;
  }
  return parsed;
}

function legacyLimits(env: Env): { dailyLimit: number; monthlyLimit: number } {
  return {
    dailyLimit: parsePositiveInt(env.DAILY_LIMIT, DEFAULT_DAILY_LIMIT),
    monthlyLimit: parsePositiveInt(env.MONTHLY_LIMIT, DEFAULT_MONTHLY_LIMIT)
  };
}

function configuredStaticTokens(env: Env): string[] {
  const tokens: string[] = [];
  if (env.PROXY_AUTH_TOKEN && env.PROXY_AUTH_TOKEN.trim().length > 0) {
    tokens.push(env.PROXY_AUTH_TOKEN.trim());
  }
  if (env.PROXY_AUTH_TOKENS) {
    for (const part of env.PROXY_AUTH_TOKENS.split(",")) {
      const trimmed = part.trim();
      if (trimmed.length > 0) {
        tokens.push(trimmed);
      }
    }
  }
  return tokens;
}

function constantTimeEqualString(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let difference = 0;
  for (let index = 0; index < a.length; index += 1) {
    difference |= a.charCodeAt(index) ^ b.charCodeAt(index);
  }
  return difference === 0;
}

async function verifyStaticProxyToken(token: string, env: Env): Promise<AuthResult | null> {
  const configured = configuredStaticTokens(env);
  if (configured.length === 0) {
    return null;
  }
  for (const candidate of configured) {
    if (constantTimeEqualString(token, candidate)) {
      const limits = legacyLimits(env);
      const userId = `legacy:${await sha256Hex(token)}`;
      return {
        ok: true,
        userId,
        plan: "legacy",
        dailyLimit: limits.dailyLimit,
        monthlyLimit: limits.monthlyLimit,
        expiresAt: null
      };
    }
  }
  return { ok: false };
}

async function verifyJwtSession(token: string, env: Env): Promise<AuthResult> {
  if (!env.JWT_SECRET) {
    return { ok: false };
  }
  const claims = await verifyJwt(token, env.JWT_SECRET);
  if (!claims) {
    return { ok: false };
  }

  if (claims.plan === "trial") {
    const hash = claims.sub.startsWith("trial:") ? claims.sub.slice(6) : claims.sub;
    const raw = await env.QUOTA_KV.get(trialKvKey(hash));
    if (!raw) {
      return { ok: false };
    }
    try {
      const record = JSON.parse(raw) as TrialRecord;
      if (!record.expiresAt || record.expiresAt <= Date.now()) {
        return { ok: false };
      }
    } catch {
      return { ok: false };
    }
  }

  if (claims.plan === "pro") {
    const raw = await env.QUOTA_KV.get(subscriptionKvKey(claims.sub));
    if (!raw) {
      return { ok: false };
    }
    try {
      const stored = JSON.parse(raw) as StoredSubscription;
      if (stored.status === "expired" || stored.status === "revoked") {
        return { ok: false };
      }
      if (
        stored.expiresAt &&
        stored.expiresAt <= Date.now() &&
        stored.status !== "grace"
      ) {
        return { ok: false };
      }
    } catch {
      return { ok: false };
    }
  }

  return {
    ok: true,
    userId: claims.sub,
    plan: claims.plan,
    dailyLimit: claims.dailyLimit,
    monthlyLimit: claims.monthlyLimit,
    expiresAt: claims.exp * 1000
  };
}

function withLegacyPlan(env: Env, userId: string): AuthResult {
  const limits = legacyLimits(env);
  return {
    ok: true,
    userId,
    plan: "legacy",
    dailyLimit: limits.dailyLimit,
    monthlyLimit: limits.monthlyLimit,
    expiresAt: null
  };
}

export async function verifyBearerToken(
  token: string | null,
  env: Env,
  fetchImpl: FetchLike
): Promise<AuthResult> {
  if (!token) {
    return { ok: false };
  }
  if (isReviewDemoToken(token)) {
    if (!isConfiguredReviewDemoCode(token, env)) {
      return { ok: false, errorMessage: REVIEW_DEMO_INVALID_MESSAGE };
    }
    const codeHash = await reviewDemoHash(token);
    return {
      ok: true,
      userId: `review:${codeHash}`,
      plan: "legacy",
      dailyLimit: REVIEW_DEMO_DAILY_LIMIT,
      monthlyLimit: REVIEW_DEMO_DAILY_LIMIT,
      expiresAt: null,
      isReviewDemo: true,
      reviewCodeHash: codeHash
    };
  }
  if (token.startsWith("rc_")) {
    const userId = await verifyRevenueCatToken(token, env, fetchImpl);
    return userId ? withLegacyPlan(env, userId) : { ok: false };
  }
  if (token.startsWith("sub_")) {
    if (!env.BETA_TOKEN_SECRET) {
      return { ok: false };
    }
    const userId = await verifyBetaToken(token, env.BETA_TOKEN_SECRET);
    return userId ? withLegacyPlan(env, userId) : { ok: false };
  }
  const staticResult = await verifyStaticProxyToken(token, env);
  if (staticResult) {
    return staticResult;
  }
  if (looksLikeJwt(token)) {
    return verifyJwtSession(token, env);
  }
  return { ok: false };
}

export function extractBearerToken(request: Request): string | null {
  const header = request.headers.get("Authorization");
  if (!header) {
    return null;
  }
  const match = /^Bearer\s+(.+)$/i.exec(header.trim());
  if (!match) {
    return null;
  }
  const token = match[1].trim();
  return token.length > 0 ? token : null;
}

export async function authenticateRequest(
  request: Request,
  env: Env,
  fetchImpl: FetchLike
): Promise<AuthResult> {
  return verifyBearerToken(extractBearerToken(request), env, fetchImpl);
}

export const verifyAuth = authenticateRequest;
