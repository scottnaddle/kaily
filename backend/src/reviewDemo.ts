import type { Env } from "./env";
import { sha256Hex } from "./jwt";

export const REVIEW_DEMO_PREFIX = "HAILY-REVIEW-";
export const REVIEW_DEMO_DAILY_LIMIT = 30;
export const REVIEW_DEMO_INVALID_MESSAGE = "인증 토큰이 올바르지 않습니다.";
export const REVIEW_DEMO_QUOTA_MESSAGE =
  "심사용 데모 코드의 오늘 사용량(30회)을 모두 사용했습니다.";
export const REVIEW_DEMO_KV_TTL_SECONDS = 172800;

const KST_OFFSET_MS = 9 * 60 * 60 * 1000;

export function isReviewDemoToken(token: string): boolean {
  return token.startsWith(REVIEW_DEMO_PREFIX);
}

function configuredReviewDemoCodes(env: Env): string[] {
  if (!env.REVIEW_DEMO_CODES) {
    return [];
  }
  return env.REVIEW_DEMO_CODES.split(",")
    .map((part) => part.trim())
    .filter((part) => part.length > 0);
}

function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let difference = 0;
  for (let index = 0; index < a.length; index += 1) {
    difference |= a.charCodeAt(index) ^ b.charCodeAt(index);
  }
  return difference === 0;
}

export function isConfiguredReviewDemoCode(token: string, env: Env): boolean {
  const configured = configuredReviewDemoCodes(env);
  if (configured.length === 0) {
    return false;
  }
  let matched = false;
  for (const candidate of configured) {
    if (constantTimeEqual(token, candidate)) {
      matched = true;
    }
  }
  return matched;
}

export async function reviewDemoHash(token: string): Promise<string> {
  return sha256Hex(token);
}

function pad2(value: number): string {
  return value.toString().padStart(2, "0");
}

export function reviewDemoDateKey(now: Date = new Date()): string {
  const shifted = new Date(now.getTime() + KST_OFFSET_MS);
  return `${shifted.getUTCFullYear()}-${pad2(shifted.getUTCMonth() + 1)}-${pad2(
    shifted.getUTCDate()
  )}`;
}

export function reviewDemoKvKey(codeHash: string, now: Date = new Date()): string {
  return `review:${codeHash}:${reviewDemoDateKey(now)}`;
}

async function readCount(kv: KVNamespace, key: string): Promise<number> {
  const raw = await kv.get(key);
  if (!raw) {
    return 0;
  }
  const parsed = Number.parseInt(raw, 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
}

export async function getReviewDemoUsageCount(
  kv: KVNamespace,
  codeHash: string,
  now: Date = new Date()
): Promise<number> {
  return readCount(kv, reviewDemoKvKey(codeHash, now));
}

export async function consumeReviewDemoQuota(
  kv: KVNamespace,
  codeHash: string,
  now: Date = new Date()
): Promise<{ allowed: boolean; used: number }> {
  const key = reviewDemoKvKey(codeHash, now);
  const used = await readCount(kv, key);
  if (used >= REVIEW_DEMO_DAILY_LIMIT) {
    return { allowed: false, used };
  }
  const next = used + 1;
  await kv.put(key, String(next), {
    expirationTtl: REVIEW_DEMO_KV_TTL_SECONDS
  });
  return { allowed: true, used: next };
}
