export const DEFAULT_DAILY_LIMIT = 150;
export const DEFAULT_MONTHLY_LIMIT = 3000;
export const DEFAULT_BURST_LIMIT = 20;

export interface QuotaLimits {
  dailyLimit?: number;
  monthlyLimit?: number;
  burstLimit?: number;
  daily?: number;
  monthly?: number;
  burst?: number;
}

export interface UsageSnapshot {
  dailyUsed: number;
  dailyLimit: number;
  monthlyUsed: number;
  monthlyLimit: number;
  dailyResetAt: string;
  monthlyResetAt: string;
}

export type QuotaExceededReason = "burst" | "daily" | "monthly";

export type QuotaCheckResult =
  | { allowed: true; usage: UsageSnapshot }
  | { allowed: false; reason: QuotaExceededReason; usage: UsageSnapshot };

const KST_OFFSET_MS = 9 * 60 * 60 * 1000;

interface KstDateParts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
}

function kstParts(now: Date): KstDateParts {
  const shifted = new Date(now.getTime() + KST_OFFSET_MS);
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth() + 1,
    day: shifted.getUTCDate(),
    hour: shifted.getUTCHours(),
    minute: shifted.getUTCMinutes()
  };
}

function pad2(value: number): string {
  return value.toString().padStart(2, "0");
}

function pad4(value: number): string {
  return value.toString().padStart(4, "0");
}

function dailyDateKey(now: Date): string {
  const parts = kstParts(now);
  return `${pad4(parts.year)}-${pad2(parts.month)}-${pad2(parts.day)}`;
}

function monthlyDateKey(now: Date): string {
  const parts = kstParts(now);
  return `${pad4(parts.year)}-${pad2(parts.month)}`;
}

function minuteDateKey(now: Date): string {
  const parts = kstParts(now);
  return `${pad4(parts.year)}-${pad2(parts.month)}-${pad2(parts.day)}T${pad2(parts.hour)}:${pad2(parts.minute)}`;
}

export function dailyResetAt(now: Date): string {
  const parts = kstParts(now);
  const next = new Date(Date.UTC(parts.year, parts.month - 1, parts.day + 1));
  return `${pad4(next.getUTCFullYear())}-${pad2(next.getUTCMonth() + 1)}-${pad2(next.getUTCDate())}T00:00:00+09:00`;
}

export function monthlyResetAt(now: Date): string {
  const parts = kstParts(now);
  const next = new Date(Date.UTC(parts.year, parts.month, 1));
  return `${pad4(next.getUTCFullYear())}-${pad2(next.getUTCMonth() + 1)}-01T00:00:00+09:00`;
}

function secondsUntil(target: string, now: Date): number {
  const targetMs = Date.parse(target);
  if (Number.isNaN(targetMs)) {
    return 60;
  }
  return Math.max(60, Math.ceil((targetMs - now.getTime()) / 1000));
}

function secondsUntilNextMinute(now: Date): number {
  const remainder = now.getTime() % 60_000;
  return Math.max(60, Math.ceil((60_000 - remainder) / 1000));
}

function dailyKey(userId: string, now: Date): string {
  return `quota:daily:${userId}:${dailyDateKey(now)}`;
}

function monthlyKey(userId: string, now: Date): string {
  return `quota:monthly:${userId}:${monthlyDateKey(now)}`;
}

function burstKey(userId: string, now: Date): string {
  return `quota:burst:${userId}:${minuteDateKey(now)}`;
}

function resolveLimits(limits: QuotaLimits | undefined): {
  daily: number;
  monthly: number;
  burst: number;
} {
  return {
    daily: limits?.dailyLimit ?? limits?.daily ?? DEFAULT_DAILY_LIMIT,
    monthly: limits?.monthlyLimit ?? limits?.monthly ?? DEFAULT_MONTHLY_LIMIT,
    burst: limits?.burstLimit ?? limits?.burst ?? DEFAULT_BURST_LIMIT
  };
}

async function readCount(kv: KVNamespace, key: string): Promise<number> {
  const raw = await kv.get(key);
  if (!raw) {
    return 0;
  }
  const parsed = Number.parseInt(raw, 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
}

export async function getUsage(
  kv: KVNamespace,
  userId: string,
  limits: QuotaLimits = {},
  now: Date = new Date()
): Promise<UsageSnapshot> {
  const resolved = resolveLimits(limits);
  const [dailyUsed, monthlyUsed] = await Promise.all([
    readCount(kv, dailyKey(userId, now)),
    readCount(kv, monthlyKey(userId, now))
  ]);
  return {
    dailyUsed,
    dailyLimit: resolved.daily,
    monthlyUsed,
    monthlyLimit: resolved.monthly,
    dailyResetAt: dailyResetAt(now),
    monthlyResetAt: monthlyResetAt(now)
  };
}

export async function checkAndIncrementQuota(
  kv: KVNamespace,
  userId: string,
  limits: QuotaLimits = {},
  now: Date = new Date()
): Promise<QuotaCheckResult> {
  const resolved = resolveLimits(limits);
  const dailyReset = dailyResetAt(now);
  const monthlyReset = monthlyResetAt(now);

  const dKey = dailyKey(userId, now);
  const mKey = monthlyKey(userId, now);
  const bKey = burstKey(userId, now);

  const [burstUsed, dailyUsed, monthlyUsed] = await Promise.all([
    readCount(kv, bKey),
    readCount(kv, dKey),
    readCount(kv, mKey)
  ]);

  const usage: UsageSnapshot = {
    dailyUsed,
    dailyLimit: resolved.daily,
    monthlyUsed,
    monthlyLimit: resolved.monthly,
    dailyResetAt: dailyReset,
    monthlyResetAt: monthlyReset
  };

  if (burstUsed >= resolved.burst) {
    return { allowed: false, reason: "burst", usage };
  }
  if (dailyUsed >= resolved.daily) {
    return { allowed: false, reason: "daily", usage };
  }
  if (monthlyUsed >= resolved.monthly) {
    return { allowed: false, reason: "monthly", usage };
  }

  const nextBurst = burstUsed + 1;
  const nextDaily = dailyUsed + 1;
  const nextMonthly = monthlyUsed + 1;

  await Promise.all([
    kv.put(bKey, String(nextBurst), { expirationTtl: secondsUntilNextMinute(now) }),
    kv.put(dKey, String(nextDaily), { expirationTtl: secondsUntil(dailyReset, now) }),
    kv.put(mKey, String(nextMonthly), { expirationTtl: secondsUntil(monthlyReset, now) })
  ]);

  return {
    allowed: true,
    usage: {
      dailyUsed: nextDaily,
      dailyLimit: resolved.daily,
      monthlyUsed: nextMonthly,
      monthlyLimit: resolved.monthly,
      dailyResetAt: dailyReset,
      monthlyResetAt: monthlyReset
    }
  };
}
