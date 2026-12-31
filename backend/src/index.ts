import { AUTH_ERROR_MESSAGE, authenticateRequest, extractBearerToken, verifyBearerToken, type AuthResult } from "./auth";
import type { Env, FetchLike } from "./env";
import { callLlm, llmApiKey, modelFromEnv, resolveLlmProvider } from "./llm";
import { normalizeProtectedWords, normalizeTone, parsePersonalizationHints } from "./personalization";
import {
  checkAndIncrementQuota,
  dailyResetAt,
  DEFAULT_BURST_LIMIT,
  DEFAULT_DAILY_LIMIT,
  DEFAULT_MONTHLY_LIMIT,
  getUsage,
  monthlyResetAt,
  type QuotaLimits,
  type UsageSnapshot
} from "./quota";
import {
  consumeReviewDemoQuota,
  getReviewDemoUsageCount,
  REVIEW_DEMO_DAILY_LIMIT,
  REVIEW_DEMO_QUOTA_MESSAGE
} from "./reviewDemo";
import { PRIVACY_HTML, SUPPORT_HTML, TERMS_HTML, htmlResponse } from "./pages";
import { shouldSkipCorrection } from "./skipFilter";
import { sha256Hex } from "./jwt";
import {
  INVALID_APPLE_TRANSACTION_MESSAGE,
  INVALID_DEVICE_ID_MESSAGE,
  PRO_DAILY_LIMIT,
  PRO_MONTHLY_LIMIT,
  TRIAL_DAILY_LIMIT,
  TRIAL_ENDED_MESSAGE,
  TRIAL_IP_LIMIT_MESSAGE,
  TRIAL_MONTHLY_LIMIT,
  TRIAL_NEW_PER_IP_PER_DAY,
  TRIAL_TTL_SECONDS,
  appleExpiryMs,
  asNumber,
  asString,
  expectedBundleId,
  extractAppleTransactionClaims,
  hashDeviceId,
  isUuid,
  issueProToken,
  issueTrialToken,
  notificationStatus,
  parseAppleEnvironment,
  subscriptionKvKey,
  trialKvKey,
  validateClaims,
  verifyAppleJws,
  type AppleEnvironment,
  type AppleTransactionClaims,
  type StoredSubscription,
  type TrialRecord
} from "./subscription";

export { expectedBundleId };
import {
  buildTransformSystemPrompt,
  buildTransformUserPrompt,
  isAcceptableTransformOutput,
  MAX_TRANSFORM_OUTPUT_TOKENS,
  MAX_TRANSFORM_REQUEST_CODEPOINTS,
  VALID_STYLE_PRESETS,
  VALID_TRANSFORM_MODES,
  VALID_TRANSLATION_LANGUAGES,
  type StylePreset,
  type TransformMode,
  type TranslationLanguage
} from "./transform";

const DEFAULT_MAX_INPUT_CHARS = 600;
const QUOTA_EXCEEDED_MESSAGE =
  "오늘 또는 이번 달 공정 사용 한도를 모두 사용했습니다.";
const BURST_LIMIT_MESSAGE = "요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.";
const JWT_SETUP_MESSAGE = "세션 인증이 아직 설정되지 않았습니다. JWT_SECRET을 구성해 주세요.";

function jsonResponse(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8"
    }
  });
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

function limitsFromAuth(env: Env, auth: AuthResult): QuotaLimits {
  if (auth.plan === "trial" || auth.plan === "pro") {
    return {
      dailyLimit: auth.dailyLimit ?? (auth.plan === "trial" ? TRIAL_DAILY_LIMIT : PRO_DAILY_LIMIT),
      monthlyLimit:
        auth.monthlyLimit ?? (auth.plan === "trial" ? TRIAL_MONTHLY_LIMIT : PRO_MONTHLY_LIMIT),
      burstLimit: DEFAULT_BURST_LIMIT
    };
  }
  return {
    dailyLimit: auth.dailyLimit ?? parsePositiveInt(env.DAILY_LIMIT, DEFAULT_DAILY_LIMIT),
    monthlyLimit: auth.monthlyLimit ?? parsePositiveInt(env.MONTHLY_LIMIT, DEFAULT_MONTHLY_LIMIT),
    burstLimit: DEFAULT_BURST_LIMIT
  };
}

function maxInputCharsFromEnv(env: Env): number {
  return parsePositiveInt(env.MAX_INPUT_CHARS, DEFAULT_MAX_INPUT_CHARS);
}

function logMetadata(metadata: {
  event?: "correct" | "transform";
  status: number;
  latencyMs: number;
  inputTokens: number;
  outputTokens: number;
  skipped: boolean;
}): void {
  console.log(
    JSON.stringify({
      event: metadata.event ?? "correct",
      status: metadata.status,
      latencyMs: metadata.latencyMs,
      inputTokens: metadata.inputTokens,
      outputTokens: metadata.outputTokens,
      skipped: metadata.skipped
    })
  );
}

function enrichUsage(usage: UsageSnapshot, auth: AuthResult): Record<string, unknown> {
  return {
    ...usage,
    plan: auth.plan ?? "legacy",
    expiresAt: auth.expiresAt ? new Date(auth.expiresAt).toISOString() : null,
    daily: { used: usage.dailyUsed, limit: usage.dailyLimit },
    monthly: { used: usage.monthlyUsed, limit: usage.monthlyLimit }
  };
}

function reviewUsage(used: number): UsageSnapshot {
  const now = new Date();
  return {
    dailyUsed: used,
    dailyLimit: REVIEW_DEMO_DAILY_LIMIT,
    monthlyUsed: used,
    monthlyLimit: REVIEW_DEMO_DAILY_LIMIT,
    dailyResetAt: dailyResetAt(now),
    monthlyResetAt: monthlyResetAt(now)
  };
}

async function readJsonBody(request: Request): Promise<
  | { ok: true; body: Record<string, unknown> }
  | { ok: false; response: Response }
> {
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return {
        ok: false,
        response: jsonResponse({ error: "요청 본문이 올바른 JSON 객체가 아닙니다." }, 400)
      };
    }
    return { ok: true, body: parsed as Record<string, unknown> };
  } catch {
    return {
      ok: false,
      response: jsonResponse({ error: "요청 본문이 올바른 JSON이 아닙니다." }, 400)
    };
  }
}

async function handleCorrect(
  request: Request,
  env: Env,
  fetchImpl: FetchLike
): Promise<Response> {
  const startedAt = Date.now();
  const auth = await authenticateRequest(request, env, fetchImpl);
  if (!auth.ok || !auth.userId) {
    return jsonResponse({ error: auth.errorMessage ?? AUTH_ERROR_MESSAGE }, 401);
  }
  const userId = auth.userId;
  const limits = limitsFromAuth(env, auth);

  let demoUsage: UsageSnapshot | null = null;
  if (auth.isReviewDemo && auth.reviewCodeHash) {
    const demoQuota = await consumeReviewDemoQuota(env.QUOTA_KV, auth.reviewCodeHash);
    demoUsage = reviewUsage(demoQuota.used);
    if (!demoQuota.allowed) {
      logMetadata({
        status: 429,
        latencyMs: Date.now() - startedAt,
        inputTokens: 0,
        outputTokens: 0,
        skipped: false
      });
      return jsonResponse(
        { error: REVIEW_DEMO_QUOTA_MESSAGE, usage: enrichUsage(demoUsage, auth) },
        429
      );
    }
  }

  let body: {
    text?: unknown;
    manual?: unknown;
    context?: unknown;
    protectedWords?: unknown;
    tone?: unknown;
  };
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonResponse({ error: "요청 본문이 올바른 JSON 객체가 아닙니다." }, 400);
    }
    body = parsed as {
      text?: unknown;
      manual?: unknown;
      context?: unknown;
      protectedWords?: unknown;
      tone?: unknown;
    };
  } catch {
    return jsonResponse({ error: "요청 본문이 올바른 JSON이 아닙니다." }, 400);
  }

  if (typeof body.text !== "string" || body.text.trim().length === 0) {
    return jsonResponse({ error: "교정할 텍스트를 입력해 주세요." }, 400);
  }

  const text = body.text;
  const maxInputChars = maxInputCharsFromEnv(env);
  if (text.length > maxInputChars) {
    return jsonResponse(
      {
        error: `텍스트가 너무 깁니다. 최대 ${maxInputChars}자까지 교정할 수 있습니다.`
      },
      400
    );
  }

  const manual = body.manual === true;
  const personalization = parsePersonalizationHints({
    context: body.context,
    protectedWords: body.protectedWords,
    tone: body.tone
  });

  if (!manual && shouldSkipCorrection(text)) {
    const usage = demoUsage ?? (await getUsage(env.QUOTA_KV, userId, limits));
    logMetadata({
      status: 200,
      latencyMs: Date.now() - startedAt,
      inputTokens: 0,
      outputTokens: 0,
      skipped: true
    });
    return jsonResponse({ corrected: text, skipped: true, usage: enrichUsage(usage, auth) }, 200);
  }

  let usageSnapshot: UsageSnapshot;
  if (demoUsage) {
    usageSnapshot = demoUsage;
  } else {
    const quota = await checkAndIncrementQuota(
      env.QUOTA_KV,
      userId,
      limits
    );
    if (!quota.allowed) {
      const message = quota.reason === "burst" ? BURST_LIMIT_MESSAGE : QUOTA_EXCEEDED_MESSAGE;
      logMetadata({
        status: 429,
        latencyMs: Date.now() - startedAt,
        inputTokens: 0,
        outputTokens: 0,
        skipped: false
      });
      return jsonResponse({ error: message, usage: enrichUsage(quota.usage, auth) }, 429);
    }
    usageSnapshot = quota.usage;
  }

  const provider = resolveLlmProvider(env);
  const apiKey = provider ? llmApiKey(env, provider) : undefined;
  if (!provider || !apiKey) {
    logMetadata({
      status: 500,
      latencyMs: Date.now() - startedAt,
      inputTokens: 0,
      outputTokens: 0,
      skipped: false
    });
    return jsonResponse({ error: "교정 서버 설정이 완료되지 않았습니다." }, 500);
  }

  try {
    const result = await callLlm({
      env,
      text,
      fetchImpl,
      personalization
    });
    logMetadata({
      status: 200,
      latencyMs: Date.now() - startedAt,
      inputTokens: result.inputTokens,
      outputTokens: result.outputTokens,
      skipped: false
    });
    return jsonResponse(
      {
        corrected: result.corrected,
        skipped: false,
        usage: enrichUsage(usageSnapshot, auth)
      },
      200
    );
  } catch {
    logMetadata({
      status: 502,
      latencyMs: Date.now() - startedAt,
      inputTokens: 0,
      outputTokens: 0,
      skipped: false
    });
    return jsonResponse({ error: "교정 요청에 실패했습니다." }, 502);
  }
}

async function handleTransform(
  request: Request,
  env: Env,
  fetchImpl: FetchLike
): Promise<Response> {
  const startedAt = Date.now();
  const auth = await authenticateRequest(request, env, fetchImpl);
  if (!auth.ok || !auth.userId) {
    return jsonResponse({ error: auth.errorMessage ?? AUTH_ERROR_MESSAGE }, 401);
  }
  const userId = auth.userId;
  const limits = limitsFromAuth(env, auth);

  let demoUsage: UsageSnapshot | null = null;
  if (auth.isReviewDemo && auth.reviewCodeHash) {
    const demoQuota = await consumeReviewDemoQuota(env.QUOTA_KV, auth.reviewCodeHash);
    demoUsage = reviewUsage(demoQuota.used);
    if (!demoQuota.allowed) {
      logMetadata({
        event: "transform",
        status: 429,
        latencyMs: Date.now() - startedAt,
        inputTokens: 0,
        outputTokens: 0,
        skipped: false
      });
      return jsonResponse(
        { error: REVIEW_DEMO_QUOTA_MESSAGE, usage: enrichUsage(demoUsage, auth) },
        429
      );
    }
  }

  let body: {
    text?: unknown;
    mode?: unknown;
    style?: unknown;
    language?: unknown;
    emojify?: unknown;
    protectedWords?: unknown;
    tone?: unknown;
  };
  try {
    const parsed: unknown = await request.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return jsonResponse({ error: "요청 본문이 올바른 JSON 객체가 아닙니다." }, 400);
    }
    body = parsed as {
      text?: unknown;
      mode?: unknown;
      style?: unknown;
      language?: unknown;
      emojify?: unknown;
      protectedWords?: unknown;
      tone?: unknown;
    };
  } catch {
    return jsonResponse({ error: "요청 본문이 올바른 JSON이 아닙니다." }, 400);
  }

  if (typeof body.text !== "string" || body.text.trim().length === 0) {
    return jsonResponse({ error: "변환할 텍스트를 입력해 주세요." }, 400);
  }
  const text = body.text;
  if (Array.from(text).length > MAX_TRANSFORM_REQUEST_CODEPOINTS) {
    return jsonResponse(
      {
        error: `텍스트가 너무 깁니다. 최대 ${MAX_TRANSFORM_REQUEST_CODEPOINTS}자까지 변환할 수 있습니다.`
      },
      400
    );
  }

  if (
    typeof body.mode !== "string" ||
    !(VALID_TRANSFORM_MODES as readonly string[]).includes(body.mode)
  ) {
    return jsonResponse({ error: "변환 모드가 올바르지 않습니다." }, 400);
  }
  const mode = body.mode as TransformMode;

  let style: StylePreset = "business";
  if (body.style !== undefined) {
    if (
      typeof body.style !== "string" ||
      !(VALID_STYLE_PRESETS as readonly string[]).includes(body.style)
    ) {
      return jsonResponse({ error: "스타일이 올바르지 않습니다." }, 400);
    }
    style = body.style as StylePreset;
  }

  let language: TranslationLanguage = "english";
  if (body.language !== undefined) {
    if (
      typeof body.language !== "string" ||
      !(VALID_TRANSLATION_LANGUAGES as readonly string[]).includes(body.language)
    ) {
      return jsonResponse({ error: "언어가 올바르지 않습니다." }, 400);
    }
    language = body.language as TranslationLanguage;
  }

  let emojify = false;
  if (body.emojify !== undefined) {
    if (typeof body.emojify !== "boolean") {
      return jsonResponse({ error: "이모지 설정이 올바르지 않습니다." }, 400);
    }
    emojify = body.emojify;
  }

  const protectedWords = normalizeProtectedWords(body.protectedWords);
  const tone = normalizeTone(body.tone);

  let usageSnapshot: UsageSnapshot;
  if (demoUsage) {
    usageSnapshot = demoUsage;
  } else {
    const quota = await checkAndIncrementQuota(
      env.QUOTA_KV,
      userId,
      limits
    );
    if (!quota.allowed) {
      const message = quota.reason === "burst" ? BURST_LIMIT_MESSAGE : QUOTA_EXCEEDED_MESSAGE;
      logMetadata({
        event: "transform",
        status: 429,
        latencyMs: Date.now() - startedAt,
        inputTokens: 0,
        outputTokens: 0,
        skipped: false
      });
      return jsonResponse({ error: message, usage: enrichUsage(quota.usage, auth) }, 429);
    }
    usageSnapshot = quota.usage;
  }

  const provider = resolveLlmProvider(env);
  const apiKey = provider ? llmApiKey(env, provider) : undefined;
  if (!provider || !apiKey) {
    logMetadata({
      event: "transform",
      status: 500,
      latencyMs: Date.now() - startedAt,
      inputTokens: 0,
      outputTokens: 0,
      skipped: false
    });
    return jsonResponse({ error: "변환 서버 설정이 완료되지 않았습니다." }, 500);
  }

  const systemPrompt = buildTransformSystemPrompt({
    mode,
    style,
    language,
    emojify,
    protectedWords,
    tone
  });
  const userPrompt = buildTransformUserPrompt(text);

  try {
    const result = await callLlm({
      env,
      text,
      fetchImpl,
      systemPrompt,
      userPrompt,
      maxTokens: MAX_TRANSFORM_OUTPUT_TOKENS,
      validateCorrection: false
    });
    if (!isAcceptableTransformOutput(result.corrected)) {
      logMetadata({
        event: "transform",
        status: 502,
        latencyMs: Date.now() - startedAt,
        inputTokens: result.inputTokens,
        outputTokens: result.outputTokens,
        skipped: false
      });
      return jsonResponse({ error: "변환 요청에 실패했습니다." }, 502);
    }
    logMetadata({
      event: "transform",
      status: 200,
      latencyMs: Date.now() - startedAt,
      inputTokens: result.inputTokens,
      outputTokens: result.outputTokens,
      skipped: false
    });
    return jsonResponse(
      {
        result: result.corrected,
        usage: enrichUsage(usageSnapshot, auth)
      },
      200
    );
  } catch {
    logMetadata({
      event: "transform",
      status: 502,
      latencyMs: Date.now() - startedAt,
      inputTokens: 0,
      outputTokens: 0,
      skipped: false
    });
    return jsonResponse({ error: "변환 요청에 실패했습니다." }, 502);
  }
}

function clientIp(request: Request): string {
  const cfConnectingIp = request.headers.get("CF-Connecting-IP")?.trim();
  if (cfConnectingIp) {
    return cfConnectingIp;
  }
  const forwarded = request.headers.get("X-Forwarded-For");
  if (forwarded) {
    const first = forwarded.split(",")[0]?.trim();
    if (first) {
      return first;
    }
  }
  return "unknown";
}

async function handleTrialAuth(request: Request, env: Env): Promise<Response> {
  if (!env.JWT_SECRET) {
    return jsonResponse({ error: JWT_SETUP_MESSAGE }, 503);
  }
  const parsed = await readJsonBody(request);
  if (!parsed.ok) {
    return parsed.response;
  }
  const deviceId = parsed.body.deviceId;
  if (typeof deviceId !== "string" || !isUuid(deviceId.trim())) {
    return jsonResponse({ error: INVALID_DEVICE_ID_MESSAGE }, 400);
  }

  const nowMs = Date.now();
  const deviceHash = await hashDeviceId(deviceId.trim());
  const key = trialKvKey(deviceHash);
  const existingRaw = await env.QUOTA_KV.get(key);
  let record: TrialRecord | null = null;
  if (existingRaw) {
    try {
      record = JSON.parse(existingRaw) as TrialRecord;
    } catch {
      record = null;
    }
  }

  if (record?.expiresAt && record.expiresAt <= nowMs) {
    return jsonResponse({ error: TRIAL_ENDED_MESSAGE }, 409);
  }

  if (!record?.expiresAt) {
    const ip = clientIp(request);
    const day = new Date(nowMs).toISOString().slice(0, 10);
    const ipKey = `trialip:${day}:${await sha256Hex(`trial-ip:${ip}`)}`;
    const rawCount = await env.QUOTA_KV.get(ipKey);
    const parsedCount = rawCount ? Number.parseInt(rawCount, 10) : 0;
    const count = Number.isFinite(parsedCount) && parsedCount > 0 ? parsedCount : 0;
    if (count >= TRIAL_NEW_PER_IP_PER_DAY) {
      return jsonResponse({ error: TRIAL_IP_LIMIT_MESSAGE }, 429);
    }
    record = {
      startedAt: nowMs,
      expiresAt: nowMs + TRIAL_TTL_SECONDS * 1000
    };
    await env.QUOTA_KV.put(key, JSON.stringify(record));
    await env.QUOTA_KV.put(ipKey, String(count + 1), { expirationTtl: 172800 });
  }

  const token = await issueTrialToken(env, deviceHash, record.expiresAt, nowMs);
  return jsonResponse(
    {
      token,
      plan: "trial",
      expiresAt: new Date(record.expiresAt).toISOString(),
      limits: { daily: TRIAL_DAILY_LIMIT, monthly: TRIAL_MONTHLY_LIMIT }
    },
    200
  );
}

async function persistAndIssuePro(
  env: Env,
  claims: AppleTransactionClaims
): Promise<Response> {
  if (!env.JWT_SECRET) {
    return jsonResponse({ error: JWT_SETUP_MESSAGE }, 503);
  }
  const nowMs = Date.now();
  const validation = validateClaims(claims, env, nowMs);
  if (!validation.ok) {
    return jsonResponse({ error: validation.error }, validation.status);
  }

  const stored: StoredSubscription = {
    originalTransactionId: claims.originalTransactionId,
    productId: claims.productId,
    expiresAt: validation.expiresAt,
    status: "active",
    bundleId: claims.bundleId,
    environment: claims.environment,
    updatedAt: nowMs,
    lastNotificationType: "CLIENT_ACTIVATE"
  };
  await env.QUOTA_KV.put(subscriptionKvKey(claims.originalTransactionId), JSON.stringify(stored));
  const issued = await issueProToken(env, claims.originalTransactionId, nowMs);
  return jsonResponse(
    {
      token: issued.token,
      plan: "pro",
      expiresAt: new Date(issued.expiresAt).toISOString(),
      limits: { daily: PRO_DAILY_LIMIT, monthly: PRO_MONTHLY_LIMIT }
    },
    200
  );
}

async function handleAppleAuth(request: Request, env: Env): Promise<Response> {
  const parsed = await readJsonBody(request);
  if (!parsed.ok) {
    return parsed.response;
  }
  const signedTransactionInfo = parsed.body.signedTransactionInfo;
  if (typeof signedTransactionInfo !== "string" || signedTransactionInfo.trim().length === 0) {
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }

  const verified = await verifyAppleJws(signedTransactionInfo.trim(), env);
  if (!verified.ok) {
    return jsonResponse({ error: verified.error }, verified.status);
  }
  const claims = extractAppleTransactionClaims(verified.payload);
  if (!claims) {
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }
  return persistAndIssuePro(env, claims);
}

async function handleAppleWebhook(request: Request, env: Env): Promise<Response> {
  const parsedBody = await readJsonBody(request);
  if (!parsedBody.ok) {
    return parsedBody.response;
  }
  const signedPayload = parsedBody.body.signedPayload;
  if (typeof signedPayload !== "string" || signedPayload.trim().length === 0) {
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }

  const verified = await verifyAppleJws(signedPayload.trim(), env);
  if (!verified.ok) {
    return jsonResponse({ error: verified.error }, verified.status);
  }

  const payload = verified.payload;
  const notificationType = asString(payload.notificationType) ?? "";
  const subtype = asString(payload.subtype);
  const signedDate = asNumber(payload.signedDate);
  const status = notificationStatus(notificationType, subtype);
  const data =
    payload.data && typeof payload.data === "object" && !Array.isArray(payload.data)
      ? (payload.data as Record<string, unknown>)
      : {};

  const outerBundleId = asString(data.bundleId);
  if (outerBundleId && outerBundleId !== expectedBundleId(env)) {
    return jsonResponse({ ok: true, ignored: true }, 200);
  }

  const nestedJws = asString(data.signedTransactionInfo);
  if (!nestedJws) {
    if (status === null) {
      return jsonResponse({ ok: true }, 200);
    }
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }

  const nested = await verifyAppleJws(nestedJws, env);
  if (!nested.ok) {
    return jsonResponse({ error: nested.error }, nested.status);
  }
  const claims = extractAppleTransactionClaims(nested.payload);
  if (!claims) {
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }
  if (claims.bundleId !== expectedBundleId(env)) {
    return jsonResponse({ error: INVALID_APPLE_TRANSACTION_MESSAGE }, 400);
  }

  const originalTransactionId = claims.originalTransactionId;
  const key = subscriptionKvKey(originalTransactionId);
  const existingRaw = await env.QUOTA_KV.get(key);
  let existing: StoredSubscription | null = null;
  if (existingRaw) {
    try {
      existing = JSON.parse(existingRaw) as StoredSubscription;
    } catch {
      existing = null;
    }
  }

  if (
    existing?.lastSignedDate !== undefined &&
    signedDate !== undefined &&
    signedDate < existing.lastSignedDate
  ) {
    return jsonResponse({ ok: true }, 200);
  }

  const nowMs = Date.now();
  const dataEnvironment: AppleEnvironment | undefined =
    parseAppleEnvironment(asString(data.environment)) ?? undefined;
  const environment: AppleEnvironment =
    dataEnvironment ?? claims.environment ?? existing?.environment ?? "Production";

  if (status === null) {
    if (existing) {
      const updated: StoredSubscription = {
        ...existing,
        updatedAt: nowMs,
        lastNotificationType: notificationType || existing.lastNotificationType,
        lastNotificationSubtype: subtype ?? existing.lastNotificationSubtype,
        lastSignedDate: signedDate ?? existing.lastSignedDate
      };
      await env.QUOTA_KV.put(key, JSON.stringify(updated));
    }
    return jsonResponse({ ok: true }, 200);
  }

  const stored: StoredSubscription = {
    originalTransactionId,
    productId: claims.productId ?? existing?.productId ?? "",
    expiresAt: appleExpiryMs(claims.expiresDate),
    status,
    bundleId: claims.bundleId ?? existing?.bundleId ?? outerBundleId,
    environment,
    updatedAt: nowMs,
    lastNotificationType: notificationType || existing?.lastNotificationType,
    lastNotificationSubtype: subtype ?? existing?.lastNotificationSubtype,
    lastSignedDate: signedDate ?? existing?.lastSignedDate
  };
  await env.QUOTA_KV.put(key, JSON.stringify(stored));

  return jsonResponse({ ok: true }, 200);
}

export async function handleRequest(
  request: Request,
  env: Env,
  fetchImpl: FetchLike = (input, init) => fetch(input, init)
): Promise<Response> {
  const url = new URL(request.url);
  const { pathname } = url;

  if (request.method === "GET" && pathname === "/health") {
    return jsonResponse({ ok: true, model: modelFromEnv(env) }, 200);
  }

  if (request.method === "GET" && pathname === "/v1/usage") {
    const token = extractBearerToken(request);
    const auth = await verifyBearerToken(token, env, fetchImpl);
    if (!auth.ok || !auth.userId) {
      return jsonResponse({ error: auth.errorMessage ?? AUTH_ERROR_MESSAGE }, 401);
    }
    if (auth.isReviewDemo && auth.reviewCodeHash) {
      const used = await getReviewDemoUsageCount(env.QUOTA_KV, auth.reviewCodeHash);
      return jsonResponse(enrichUsage(reviewUsage(used), auth), 200);
    }
    const usage = await getUsage(env.QUOTA_KV, auth.userId, limitsFromAuth(env, auth));
    return jsonResponse(enrichUsage(usage, auth), 200);
  }

  if (request.method === "POST" && pathname === "/v1/correct") {
    return handleCorrect(request, env, fetchImpl);
  }

  if (request.method === "POST" && pathname === "/v1/transform") {
    return handleTransform(request, env, fetchImpl);
  }

  if (request.method === "POST" && pathname === "/v1/auth/trial") {
    return handleTrialAuth(request, env);
  }

  if (request.method === "POST" && pathname === "/v1/auth/apple") {
    return handleAppleAuth(request, env);
  }

  if (request.method === "POST" && pathname === "/v1/webhooks/apple") {
    return handleAppleWebhook(request, env);
  }

  if (request.method === "GET" || request.method === "HEAD") {
    const headOnly = request.method === "HEAD";
    if (pathname === "/privacy") {
      return htmlResponse(PRIVACY_HTML, headOnly);
    }
    if (pathname === "/terms") {
      return htmlResponse(TERMS_HTML, headOnly);
    }
    if (pathname === "/support") {
      return htmlResponse(SUPPORT_HTML, headOnly);
    }
  }

  return jsonResponse({ error: "Not found" }, 404);
}

export default {
  async fetch(
    request: Request,
    env: Env,
    _ctx: ExecutionContext
  ): Promise<Response> {
    return handleRequest(request, env);
  }
};
