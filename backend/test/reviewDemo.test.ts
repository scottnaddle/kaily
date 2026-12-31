import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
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
}

function makeEnv(kv: InMemoryKV, overrides: Partial<Env> = {}): Env {
  return {
    QUOTA_KV: kv as unknown as KVNamespace,
    ANTHROPIC_API_KEY: "test-anthropic-key",
    ANTHROPIC_MODEL: "claude-haiku-5-5",
    DAILY_LIMIT: "250",
    MONTHLY_LIMIT: "5000",
    MAX_INPUT_CHARS: "600",
    APP_ATTEST_ENFORCE: "false",
    ...overrides
  };
}

function makeRequest(
  path: string,
  options: {
    method?: string;
    token?: string;
    body?: unknown;
  } = {}
): Request {
  const headers = new Headers();
  if (options.token !== undefined) {
    headers.set("Authorization", `Bearer ${options.token}`);
  }
  const method = options.method ?? "GET";
  let body: string | undefined;
  if (options.body !== undefined) {
    headers.set("Content-Type", "application/json");
    body = JSON.stringify(options.body);
  }
  return new Request(`https://proxy.example${path}`, { method, headers, body });
}

function anthropicResponse(text: string): Response {
  return new Response(
    JSON.stringify({
      content: [{ type: "text", text }],
      usage: { input_tokens: 10, output_tokens: 8 }
    }),
    { status: 200, headers: { "Content-Type": "application/json" } }
  );
}

function makeFetch(corrected = "오늘 날씨가 좋아요."): {
  fetchImpl: FetchLike;
  calls: string[];
} {
  const calls: string[] = [];
  const fetchImpl: FetchLike = async (input) => {
    const url = typeof input === "string" ? input : input.url;
    calls.push(url);
    return anthropicResponse(corrected);
  };
  return { fetchImpl, calls };
}

async function readJson(response: Response): Promise<any> {
  return response.json();
}

describe("review demo codes", () => {
  let kv: InMemoryKV;

  beforeEach(() => {
    kv = new InMemoryKV();
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("rejects demo codes when the feature is off", async () => {
    const env = makeEnv(kv);
    const { fetchImpl, calls } = makeFetch();
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token: "HAILY-REVIEW-TEST",
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(401);
    expect(await readJson(response)).toEqual({
      error: "인증 토큰이 올바르지 않습니다."
    });
    expect(calls).toHaveLength(0);
    expect(kv.store.size).toBe(0);
  });

  it("accepts a valid code under the daily limit without logging it", async () => {
    const env = makeEnv(kv, {
      REVIEW_DEMO_CODES: "HAILY-REVIEW-TEST, HAILY-REVIEW-OTHER"
    });
    const token = "HAILY-REVIEW-TEST";
    const input = "시크릿입력문장 테스트입니다.";
    const { fetchImpl, calls } = makeFetch("시크릿 교정문장 테스트입니다.");
    const logSpy = vi.spyOn(console, "log").mockImplementation(() => {});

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
    const body = await readJson(response);
    expect(body.corrected).toBe("시크릿 교정문장 테스트입니다.");
    expect(body.usage.dailyLimit).toBe(30);
    expect(body.usage.dailyUsed).toBe(1);
    expect(calls).toHaveLength(1);
    const reviewKeys = Array.from(kv.store.keys()).filter((key) =>
      key.startsWith("review:")
    );
    expect(reviewKeys).toHaveLength(1);
    expect(reviewKeys[0]).toMatch(/^review:[0-9a-f]{64}:\d{4}-\d{2}-\d{2}$/);

    const allLogs = logSpy.mock.calls
      .flat()
      .map((value) => String(value))
      .join("\n");
    expect(allLogs).not.toContain(token);
    expect(allLogs).not.toContain(input);
  });

  it("rejects the 31st request in a day", async () => {
    const env = makeEnv(kv, { REVIEW_DEMO_CODES: "HAILY-REVIEW-TEST" });
    const { fetchImpl, calls } = makeFetch();
    for (let index = 0; index < 30; index += 1) {
      const response = await handleRequest(
        makeRequest("/v1/correct", {
          method: "POST",
          token: "HAILY-REVIEW-TEST",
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
        token: "HAILY-REVIEW-TEST",
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(blocked.status).toBe(429);
    const body = await readJson(blocked);
    expect(body.error).toBe(
      "심사용 데모 코드의 오늘 사용량(30회)을 모두 사용했습니다."
    );
    expect(body.usage.dailyUsed).toBe(30);
    expect(calls).toHaveLength(30);
  });

  it("rejects an invalid code when configured codes exist", async () => {
    const env = makeEnv(kv, { REVIEW_DEMO_CODES: "HAILY-REVIEW-GOOD" });
    const { fetchImpl, calls } = makeFetch();
    const response = await handleRequest(
      makeRequest("/v1/correct", {
        method: "POST",
        token: "HAILY-REVIEW-BAD",
        body: { text: "오늘 날씨가 좋아요." }
      }),
      env,
      fetchImpl
    );
    expect(response.status).toBe(401);
    expect(await readJson(response)).toEqual({
      error: "인증 토큰이 올바르지 않습니다."
    });
    expect(calls).toHaveLength(0);
  });

  it("accepts a demo code on transform and usage routes", async () => {
    const env = makeEnv(kv, { REVIEW_DEMO_CODES: "HAILY-REVIEW-TEST" });
    const { fetchImpl } = makeFetch("Hello.");
    const transform = await handleRequest(
      makeRequest("/v1/transform", {
        method: "POST",
        token: "HAILY-REVIEW-TEST",
        body: { text: "안녕하세요.", mode: "translate", language: "english" }
      }),
      env,
      fetchImpl
    );
    expect(transform.status).toBe(200);

    const usage = await handleRequest(
      makeRequest("/v1/usage", { token: "HAILY-REVIEW-TEST" }),
      env,
      fetchImpl
    );
    expect(usage.status).toBe(200);
    const body = await readJson(usage);
    expect(body.dailyLimit).toBe(30);
    expect(body.dailyUsed).toBe(1);
  });
});
