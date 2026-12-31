import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { signBetaToken } from "../src/auth";
import type { Env, FetchLike } from "../src/env";
import { handleRequest } from "../src/index";

class InMemoryKV {
  readonly store = new Map<string, string>();
  private readonly expirations = new Map<string, number>();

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

const BETA_SECRET = "test-beta-secret";
const USER_ID = "user-123";

function makeEnv(kv: InMemoryKV, overrides: Partial<Env> = {}): Env {
  return {
    QUOTA_KV: kv as unknown as KVNamespace,
    ANTHROPIC_API_KEY: "test-anthropic-key",
    ANTHROPIC_MODEL: "claude-haiku-5-5",
    DAILY_LIMIT: "250",
    MONTHLY_LIMIT: "5000",
    MAX_INPUT_CHARS: "600",
    APP_ATTEST_ENFORCE: "false",
    BETA_TOKEN_SECRET: BETA_SECRET,
    ...overrides
  };
}

function makeRequest(
  path: string,
  options: {
    method?: string;
    token?: string | null;
    body?: unknown;
  } = {}
): Request {
  const headers = new Headers();
  if (options.token !== null && options.token !== undefined) {
    headers.set("Authorization", `Bearer ${options.token}`);
  }
  const method = options.method ?? "GET";
  let body: string | undefined;
  if (options.body !== undefined) {
    headers.set("Content-Type", "application/json");
    body = typeof options.body === "string" ? options.body : JSON.stringify(options.body);
  }
  return new Request(`https://proxy.example${path}`, {
    method,
    headers,
    body
  });
}

function anthropicResponse(text: string, inputTokens = 12, outputTokens = 9): Response {
  return new Response(
    JSON.stringify({
      content: [{ type: "text", text }],
      usage: { input_tokens: inputTokens, output_tokens: outputTokens }
    }),
    { status: 200, headers: { "Content-Type": "application/json" } }
  );
}

interface FetchTracker {
  urls: string[];
  anthropicRequests: Array<{ url: string; init?: RequestInit }>;
  revenueCatRequests: Array<{ url: string; init?: RequestInit }>;
}

function makeFetch(
  handler: (url: string, init?: RequestInit) => Response | Promise<Response>
): { fetchImpl: FetchLike; tracker: FetchTracker } {
  const tracker: FetchTracker = {
    urls: [],
    anthropicRequests: [],
    revenueCatRequests: []
  };
  const fetchImpl: FetchLike = async (input, init) => {
    const url = typeof input === "string" ? input : input.url;
    tracker.urls.push(url);
    if (url.startsWith("https://api.anthropic.com")) {
      tracker.anthropicRequests.push({ url, init });
    }
    if (url.startsWith("https://api.revenuecat.com")) {
      tracker.revenueCatRequests.push({ url, init });
    }
    return handler(url, init);
  };
  return { fetchImpl, tracker };
}

function makeCorrectFetch(corrected = "오늘 점심 뭐 먹지.") {
  return makeFetch((url) => {
    if (url.startsWith("https://api.anthropic.com")) {
      return anthropicResponse(corrected);
    }
    return new Response("{}", { status: 404 });
  });
}

async function betaToken(userId = USER_ID): Promise<string> {
  return signBetaToken(userId, BETA_SECRET);
}

async function readJson(response: Response): Promise<any> {
  return response.json();
}

describe("worker routes and auth", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("GET /health returns ok and model", async () => {
    const env = makeEnv(kv);
    const { fetchImpl } = makeFetch(() => new Response("{}"));
    const response = await handleRequest(
      makeRequest("/health"),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = await readJson(response);
    expect(body).toEqual({ ok: true, model: "claude-haiku-5-5" });
  });

  it("GET /health falls back to default model", async () => {
    const env = makeEnv(kv, { ANTHROPIC_MODEL: "" });
    const { fetchImpl } = makeFetch(() => new Response("{}"));
    const response = await handleRequest(
      makeRequest("/health"),
      env,
      fetchImpl
    );
    expect(await readJson(response)).toEqual({
      ok: true,
      model: "claude-haiku-5-5"
    });
  });

  it("rejects missing token with 401", async () => {
    const env = makeEnv(kv);
    const { fetchImpl, tracker } = makeCorrectFetch();
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token: null,
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(401);
    expect(await readJson(response)).toEqual({
      error: "구독 인증이 만료되었거나 토큰이 올바르지 않습니다."
    });
    expect(tracker.anthropicRequests).toHaveLength(0);
  });

  it("rejects invalid token format with 401", async () => {
    const env = makeEnv(kv);
    const { fetchImpl } = makeCorrectFetch();
    for (const token of ["invalid", "rc_", "sub_user", "sub_.abcd"]) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(401);
    }
  });

  it("rejects beta token with a bad signature", async () => {
    const env = makeEnv(kv);
    const { fetchImpl } = makeCorrectFetch();
    const valid = await betaToken();
    const payload = valid.slice(0, valid.lastIndexOf(".") + 1);
    const badSignature = valid.slice(0, -1) + (valid.endsWith("0") ? "1" : "0");
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token: badSignature,
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(401);
    expect(payload).toBe("sub_user-123.");
  });

  it("accepts a valid HMAC beta token", async () => {
    const env = makeEnv(kv);
    const { fetchImpl, tracker } = makeCorrectFetch("오늘 점심 뭐 먹지.");
    const token = await betaToken();
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "오늘 점싱 머먹지." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = await readJson(response);
    expect(body.corrected).toBe("오늘 점심 뭐 먹지.");
    expect(body.skipped).toBe(false);
    expect(tracker.anthropicRequests).toHaveLength(1);
  });

  it("verifies RevenueCat active entitlement and caches the result", async () => {
    const env = makeEnv(kv, { REVENUECAT_SECRET_KEY: "rc-secret-key" });
    const { fetchImpl, tracker } = makeFetch((url) => {
      if (url.startsWith("https://api.revenuecat.com")) {
        return new Response(
          JSON.stringify({
            subscriber: {
              entitlements: {
                pro: { expires_date: null }
              }
            }
          }),
          { status: 200, headers: { "Content-Type": "application/json" } }
        );
      }
      return anthropicResponse("오늘 날씨가 좋아요.");
    });

    for (let index = 0; index < 2; index += 1) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token: "rc_app-user-1",
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(200);
    }

    expect(tracker.revenueCatRequests).toHaveLength(1);
    expect(tracker.revenueCatRequests[0].url).toBe(
      "https://api.revenuecat.com/v1/subscribers/app-user-1"
    );
    const headers = new Headers(tracker.revenueCatRequests[0].init?.headers);
    expect(headers.get("Authorization")).toBe("Bearer rc-secret-key");
    expect(kv.store.has("rc_ent:app-user-1")).toBe(true);
  });

  it("accepts RevenueCat plus entitlement with a future expiry", async () => {
    const env = makeEnv(kv, { REVENUECAT_SECRET_KEY: "rc-secret-key" });
    const future = new Date(Date.now() + 86_400_000).toISOString();
    const { fetchImpl } = makeFetch((url) => {
      if (url.startsWith("https://api.revenuecat.com")) {
        return new Response(
          JSON.stringify({
            subscriber: {
              entitlements: {
                plus: { expires_date: future }
              }
            }
          }),
          { status: 200, headers: { "Content-Type": "application/json" } }
        );
      }
      return anthropicResponse("오늘 날씨가 좋아요.");
    });
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token: "rc_app-user-2",
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
  });

  it("rejects RevenueCat inactive and expired entitlements", async () => {
    const env = makeEnv(kv, { REVENUECAT_SECRET_KEY: "rc-secret-key" });
    const past = new Date(Date.now() - 86_400_000).toISOString();
    for (const entitlements of [
      {},
      { pro: { expires_date: past } },
      { basic: { expires_date: null } }
    ]) {
      const { fetchImpl } = makeFetch((url) => {
        if (url.startsWith("https://api.revenuecat.com")) {
          return new Response(JSON.stringify({ subscriber: { entitlements } }), {
            status: 200,
            headers: { "Content-Type": "application/json" }
          });
        }
        return anthropicResponse("should not be called");
      });
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token: `rc_${JSON.stringify(entitlements).length}`,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(401);
    }
  });

  it("GET /v1/usage requires auth and returns snapshot", async () => {
    const env = makeEnv(kv);
    const { fetchImpl } = makeFetch(() => new Response("{}"));
    const unauthorized = await handleRequest(
      makeRequest("/v1/usage"),
      env,
      fetchImpl
    );
    expect(unauthorized.status).toBe(401);

    const token = await betaToken();
    const response = await handleRequest(
      makeRequest("/v1/usage", { token }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = await readJson(response);
    expect(body.dailyUsed).toBe(0);
    expect(body.dailyLimit).toBe(250);
    expect(body.monthlyUsed).toBe(0);
    expect(body.monthlyLimit).toBe(5000);
    expect(body.dailyResetAt).toMatch(/T00:00:00\+09:00$/);
    expect(body.monthlyResetAt).toMatch(/^\d{4}-\d{2}-01T00:00:00\+09:00$/);
  });
});

describe("skip filter and manual mode", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  it("skips trivial replies when manual is false without quota or Anthropic call", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    for (const text of ["ㅋㅋㅋ", "응", "ㅎㅎ...", "123"]) {
      const { fetchImpl, tracker } = makeCorrectFetch("SHOULD NOT HAPPEN");
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text, manual: false }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(200);
      const body = await readJson(response);
      expect(body.corrected).toBe(text);
      expect(body.skipped).toBe(true);
      expect(body.usage.dailyUsed).toBe(0);
      expect(tracker.anthropicRequests).toHaveLength(0);
    }
  });

  it("calls Anthropic for trivial replies when manual is true", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const { fetchImpl, tracker } = makeCorrectFetch("ㅋㅋㅋ");
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "ㅋㅋㅋ", manual: true }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = await readJson(response);
    expect(body.skipped).toBe(false);
    expect(body.usage.dailyUsed).toBe(1);
    expect(tracker.anthropicRequests).toHaveLength(1);
  });
});

describe("quota enforcement", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  it("enforces the daily limit with a Korean message and usage", async () => {
    const env = makeEnv(kv, { DAILY_LIMIT: "2", MONTHLY_LIMIT: "100" });
    const token = await betaToken();
    const { fetchImpl } = makeCorrectFetch("오늘 날씨가 좋아요.");
    for (let index = 0; index < 2; index += 1) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(200);
    }
    const blocked = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(blocked.status).toBe(429);
    const body = await readJson(blocked);
    expect(body.error).toBe("오늘 또는 이번 달 공정 사용 한도를 모두 사용했습니다.");
    expect(body.usage.dailyUsed).toBe(2);
    expect(body.usage.dailyLimit).toBe(2);
  });

  it("enforces the monthly limit", async () => {
    const env = makeEnv(kv, { DAILY_LIMIT: "100", MONTHLY_LIMIT: "2" });
    const token = await betaToken();
    const { fetchImpl } = makeCorrectFetch("오늘 날씨가 좋아요.");
    for (let index = 0; index < 2; index += 1) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(200);
    }
    const blocked = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(blocked.status).toBe(429);
    const body = await readJson(blocked);
    expect(body.error).toBe("오늘 또는 이번 달 공정 사용 한도를 모두 사용했습니다.");
    expect(body.usage.monthlyUsed).toBe(2);
    expect(body.usage.monthlyLimit).toBe(2);
  });

  it("enforces the 20 requests per minute burst limit", async () => {
    const env = makeEnv(kv, { DAILY_LIMIT: "1000", MONTHLY_LIMIT: "1000" });
    const token = await betaToken();
    const { fetchImpl } = makeCorrectFetch("오늘 날씨가 좋아요.");
    for (let index = 0; index < 20; index += 1) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(200);
    }
    const blocked = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(blocked.status).toBe(429);
    const body = await readJson(blocked);
    expect(typeof body.error).toBe("string");
    expect(body.error.length).toBeGreaterThan(0);
    expect(body.usage.dailyUsed).toBe(20);
  });
});

describe("input validation", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  it("rejects empty input with 400", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const { fetchImpl, tracker } = makeCorrectFetch();
    for (const body of [{ text: "" }, { text: "   " }, {}]) {
      const response = await handleRequest(
        makeRequest("/v1/correct", { method: "POST", token, body }),
        env,
        fetchImpl
      );
      expect(response.status).toBe(400);
      const payload = await readJson(response);
      expect(typeof payload.error).toBe("string");
      expect(payload.error.length).toBeGreaterThan(0);
    }
    expect(tracker.anthropicRequests).toHaveLength(0);
  });

  it("rejects input longer than 600 characters with 400", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const { fetchImpl, tracker } = makeCorrectFetch();
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: "가".repeat(601) }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(400);
    const payload = await readJson(response);
    expect(payload.error).toContain("600");
    expect(tracker.anthropicRequests).toHaveLength(0);
  });

  it("accepts input of exactly 600 characters", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const text = "가".repeat(600);
    const { fetchImpl } = makeCorrectFetch(text);
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
  });
});

describe("Anthropic request, response validation, and privacy", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("sends the expected Messages API payload without temperature", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const { fetchImpl, tracker } = makeCorrectFetch("오늘 점심 뭐 먹지.");
    const original = "오늘 점싱 머먹지.";
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: original }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);
    const request = tracker.anthropicRequests[0];
    expect(request.url).toBe("https://api.anthropic.com/v1/messages");
    const headers = new Headers(request.init?.headers);
    expect(headers.get("Content-Type")).toBe("application/json");
    expect(headers.get("x-api-key")).toBe("test-anthropic-key");
    expect(headers.get("anthropic-version")).toBe("2023-06-01");

    const payload = JSON.parse(String(request.init?.body));
    expect(payload.model).toBe("claude-haiku-5-5");
    expect(payload.max_tokens).toBe(1024);
    expect(payload.thinking).toEqual({ type: "disabled" });
    expect("temperature" in payload).toBe(false);
    expect(payload.system).toContain("한국어 맞춤법, 띄어쓰기, 문맥 교정기");
    expect(payload.system).toContain("내력");
    expect(payload.system).toContain("매력");
    expect(payload.messages).toHaveLength(1);
    expect(payload.messages[0].role).toBe("user");
    expect(payload.messages[0].content).toBe(
      `다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n${original}`
    );
  });

  it("strips markdown code fences and surrounding quotes", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const fence = "```";
    const cases = [
      `${fence}\n오늘 날씨가 좋아요.\n${fence}`,
      `${fence}text\n오늘 날씨가 좋아요.\n${fence}`,
      `"오늘 날씨가 좋아요."`,
      `'오늘 날씨가 좋아요.'`,
      `\u201C오늘 날씨가 좋아요.\u201D`,
      `「오늘 날씨가 좋아요.」`
    ];
    for (const rawText of cases) {
      const { fetchImpl } = makeFetch(() => anthropicResponse(rawText));
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token,
          body: { text: "오늘 날씨가 좋아요." }
        }),
        env,
        fetchImpl
      );
      const body = await readJson(response);
      expect(body.corrected).toBe("오늘 날씨가 좋아요.");
    }
  });

  it("falls back to the original text when the response is invalid", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const original = "짧은 문장입니다.";

    const oversized = makeFetch(() => anthropicResponse("가".repeat(80)));
    let response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: original }
      }),
      env,
      oversized.fetchImpl
    );
    let body = await readJson(response);
    expect(body.corrected).toBe(original);

    const newline = makeFetch(() => anthropicResponse("짧은 문장\n입니다."));
    response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: original }
      }),
      env,
      newline.fetchImpl
    );
    body = await readJson(response);
    expect(body.corrected).toBe(original);

    const empty = makeFetch(() => anthropicResponse(""));
    response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: original }
      }),
      env,
      empty.fetchImpl
    );
    body = await readJson(response);
    expect(body.corrected).toBe(original);
  });

  it("never logs input or corrected text and only logs anonymous metadata", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const input = "시크릿입력문장 테스트입니다.";
    const corrected = "시크릿 교정문장 테스트입니다.";
    const { fetchImpl } = makeCorrectFetch(corrected);
    const logSpy = vi.spyOn(console, "log").mockImplementation(() => {});
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => {});

    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: input }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(200);

    const allLogs = [...logSpy.mock.calls, ...errorSpy.mock.calls]
      .flat()
      .map((value) => String(value))
      .join("\n");
    expect(allLogs).not.toContain(input);
    expect(allLogs).not.toContain(corrected);
    expect(allLogs).not.toContain(input.slice(0, 6));
    expect(allLogs).not.toContain(corrected.slice(0, 8));

    expect(logSpy).toHaveBeenCalled();
    const metadata = JSON.parse(String(logSpy.mock.calls[0][0]));
    expect(metadata.event).toBe("correct");
    expect(metadata.status).toBe(200);
    expect(typeof metadata.latencyMs).toBe("number");
    expect(metadata.inputTokens).toBe(12);
    expect(metadata.outputTokens).toBe(9);
    expect(metadata.skipped).toBe(false);
    expect(Object.keys(metadata).sort()).toEqual(
      ["event", "inputTokens", "latencyMs", "outputTokens", "skipped", "status"].sort()
    );
  });

  it("handles Anthropic HTTP errors without leaking text", async () => {
    const env = makeEnv(kv);
    const token = await betaToken();
    const input = "시크릿입력문장 테스트입니다.";
    const { fetchImpl } = makeFetch(
      () => new Response(JSON.stringify({ error: "boom" }), { status: 500 })
    );
    const logSpy = vi.spyOn(console, "log").mockImplementation(() => {});
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => {});
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token,
        body: { text: input }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(502);
    const body = await readJson(response);
    expect(body.error).toBe("교정 요청에 실패했습니다.");
    const allLogs = [...logSpy.mock.calls, ...errorSpy.mock.calls]
      .flat()
      .map((value) => String(value))
      .join("\n");
    expect(allLogs).not.toContain(input);
  });
});
