import { describe, expect, it } from "vitest";
import type { Env, FetchLike } from "../src/env";
import { callGemini, DEFAULT_GEMINI_MODEL, geminiEndpoint } from "../src/gemini";
import { handleRequest } from "../src/index";
import { modelFromEnv, resolveLlmProvider } from "../src/llm";
import { signBetaToken } from "../src/auth";

class InMemoryKV {
  readonly store = new Map<string, string>();

  async get(key: string): Promise<string | null> {
    return this.store.get(key) ?? null;
  }

  async put(key: string, value: string): Promise<void> {
    this.store.set(key, value);
  }

  async delete(key: string): Promise<void> {
    this.store.delete(key);
  }

  async list(): Promise<{ keys: Array<{ name: string }>; list_complete: boolean }> {
    return {
      keys: Array.from(this.store.keys()).map((name) => ({ name })),
      list_complete: true
    };
  }
}

function geminiResponse(text: string, inputTokens = 11, outputTokens = 8): Response {
  return new Response(
    JSON.stringify({
      candidates: [{ content: { parts: [{ text }] } }],
      usageMetadata: { promptTokenCount: inputTokens, candidatesTokenCount: outputTokens }
    }),
    { status: 200, headers: { "Content-Type": "application/json" } }
  );
}

describe("LLM provider selection", () => {
  it("defaults to gemini-3.5-flash-lite", () => {
    expect(DEFAULT_GEMINI_MODEL).toBe("gemini-3.5-flash-lite");
  });

  it("prefers gemini when GEMINI_API_KEY is present and LLM_PROVIDER is unset", () => {
    const env = {
      QUOTA_KV: {} as KVNamespace,
      GEMINI_API_KEY: "gemini-key",
      ANTHROPIC_API_KEY: "anthropic-key"
    } as Env;
    expect(resolveLlmProvider(env)).toBe("gemini");
    expect(modelFromEnv(env)).toBe("gemini-3.5-flash-lite");
  });

  it("falls back to anthropic when only ANTHROPIC_API_KEY is present", () => {
    const env = {
      QUOTA_KV: {} as KVNamespace,
      ANTHROPIC_API_KEY: "anthropic-key",
      ANTHROPIC_MODEL: "claude-haiku-5-5"
    } as Env;
    expect(resolveLlmProvider(env)).toBe("anthropic");
    expect(modelFromEnv(env)).toBe("claude-haiku-5-5");
  });

  it("honors explicit LLM_PROVIDER=anthropic even if Gemini key exists", () => {
    const env = {
      QUOTA_KV: {} as KVNamespace,
      LLM_PROVIDER: "anthropic",
      GEMINI_API_KEY: "gemini-key",
      ANTHROPIC_API_KEY: "anthropic-key",
      ANTHROPIC_MODEL: "claude-haiku-5-5"
    } as Env;
    expect(resolveLlmProvider(env)).toBe("anthropic");
  });
});

describe("Gemini generateContent client", () => {
  it("posts to the default flash-lite model and cleans the candidate text", async () => {
    const calls: Array<{ url: string; init?: RequestInit }> = [];
    const fetchImpl: FetchLike = async (input, init) => {
      const url = typeof input === "string" ? input : input.url;
      calls.push({ url, init });
      return geminiResponse("```\n오늘 점심 뭐 먹지.\n```");
    };

    const result = await callGemini({
      apiKey: "test-gemini-key",
      text: "오늘 점싱 머먹지.",
      fetchImpl
    });

    expect(result.corrected).toBe("오늘 점심 뭐 먹지.");
    expect(result.inputTokens).toBe(11);
    expect(result.outputTokens).toBe(8);
    expect(calls).toHaveLength(1);
    expect(calls[0].url).toContain(geminiEndpoint("gemini-3.5-flash-lite"));
    expect(calls[0].url).toContain("key=test-gemini-key");
    const payload = JSON.parse(String(calls[0].init?.body));
    expect(payload.generationConfig.temperature).toBe(0);
    expect(payload.generationConfig.thinkingConfig.thinkingLevel).toBe("minimal");
    expect(payload.contents[0].role).toBe("user");
  });

  it("routes /v1/correct and /v1/transform through Gemini when selected", async () => {
    const kv = new InMemoryKV();
    const env: Env = {
      QUOTA_KV: kv as unknown as KVNamespace,
      GEMINI_API_KEY: "test-gemini-key",
      GEMINI_MODEL: "gemini-3.5-flash-lite",
      BETA_TOKEN_SECRET: "test-beta-secret",
      DAILY_LIMIT: "150",
      MONTHLY_LIMIT: "3000"
    };
    const token = await signBetaToken("gemini-user", "test-beta-secret");
    const urls: string[] = [];
    const fetchImpl: FetchLike = async (input) => {
      const url = typeof input === "string" ? input : input.url;
      urls.push(url);
      return geminiResponse("교정된 문장입니다.");
    };

    const health = await handleRequest(new Request("https://proxy.example/health"), env, fetchImpl);
    expect(await health.json()).toEqual({ ok: true, model: "gemini-3.5-flash-lite" });

    const correct = await handleRequest(
      new Request("https://proxy.example/v1/correct", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ text: "교정할 문장입니다." })
      }),
      env,
      fetchImpl
    );
    expect(correct.status).toBe(200);
    const correctBody = (await correct.json()) as { corrected: string };
    expect(correctBody.corrected).toBe("교정된 문장입니다.");

    const transform = await handleRequest(
      new Request("https://proxy.example/v1/transform", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json"
        },
        body: JSON.stringify({ text: "안녕하세요", mode: "translate", language: "english" })
      }),
      env,
      fetchImpl
    );
    expect(transform.status).toBe(200);
    expect(urls.some((url) => url.includes("generativelanguage.googleapis.com"))).toBe(true);
    expect(urls.some((url) => url.includes("api.anthropic.com"))).toBe(false);
  });
});
