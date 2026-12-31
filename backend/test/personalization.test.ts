import { describe, expect, it } from "vitest";
import { signBetaToken } from "../src/auth";
import type { Env, FetchLike } from "../src/env";
import { handleRequest } from "../src/index";
import { CONTEXT_RULES, KOREAN_CORRECTION_INSTRUCTIONS } from "../src/prompt";

const BETA_SECRET = "test-beta-secret";
const USER_ID = "user-123";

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

function makeEnv(kv: InMemoryKV): Env {
  return {
    QUOTA_KV: kv as unknown as KVNamespace,
    ANTHROPIC_API_KEY: "test-anthropic-key",
    ANTHROPIC_MODEL: "claude-haiku-5-5",
    DAILY_LIMIT: "250",
    MONTHLY_LIMIT: "5000",
    MAX_INPUT_CHARS: "600",
    APP_ATTEST_ENFORCE: "false",
    BETA_TOKEN_SECRET: BETA_SECRET
  };
}

function makeRequest(body: unknown): Request {
  return new Request("https://proxy.example/v1/correct", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${token}`
    },
    body: JSON.stringify(body)
  });
}

let token = "";

function makeAnthropicResponse(text: string): Response {
  return new Response(
    JSON.stringify({
      content: [{ type: "text", text }],
      usage: { input_tokens: 10, output_tokens: 5 }
    }),
    { status: 200, headers: { "Content-Type": "application/json" } }
  );
}

function makeFetch(corrected: string) {
  const requests: Array<{ url: string; init?: RequestInit }> = [];
  const fetchImpl: FetchLike = async (input, init) => {
    const url = typeof input === "string" ? input : input.url;
    requests.push({ url, init });
    return makeAnthropicResponse(corrected);
  };
  return { fetchImpl, requests };
}

async function getToken(): Promise<string> {
  if (!token) {
    token = await signBetaToken(USER_ID, BETA_SECRET);
  }
  return token;
}

describe("personalization hints in /v1/correct", () => {
  it("leaves the Anthropic request unchanged when no hints are provided", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("오늘 점심 뭐 먹지.");
    const response = await handleRequest(
      makeRequest({ text: "오늘 점싱 머먹지." }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    expect(requests).toHaveLength(1);

    const payload = JSON.parse(String(requests[0].init?.body));
    expect(payload.system).toBe(KOREAN_CORRECTION_INSTRUCTIONS);
    expect(typeof payload.system).toBe("string");
    expect(payload.messages).toHaveLength(1);
    expect(payload.messages[0].content).toBe(
      "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n오늘 점싱 머먹지."
    );
  });

  it("ignores malformed hint fields and keeps the legacy request", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("오늘 날씨가 좋아요.");
    const response = await handleRequest(
      makeRequest({
        text: "오늘 날씨가 좋아요.",
        context: "not-an-array",
        protectedWords: { bad: true },
        tone: "invalid"
      }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    const payload = JSON.parse(String(requests[0].init?.body));
    expect(payload.system).toBe(KOREAN_CORRECTION_INSTRUCTIONS);
    expect(payload.messages[0].content).toBe(
      "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n오늘 날씨가 좋아요."
    );
  });

  it("builds cached system blocks and contextual user prompt when hints are present", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("됐어.");
    const response = await handleRequest(
      makeRequest({
        text: "됬어.",
        context: ["이전 문장.", "또 이전."],
        protectedWords: ["유비온", "노리"],
        tone: "polite"
      }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);

    const payload = JSON.parse(String(requests[0].init?.body));
    expect(Array.isArray(payload.system)).toBe(true);
    expect(payload.system).toHaveLength(2);
    expect(payload.system[0]).toEqual({
      type: "text",
      text: KOREAN_CORRECTION_INSTRUCTIONS,
      cache_control: { type: "ephemeral" }
    });
    expect(payload.system[1].type).toBe("text");
    expect(payload.system[1].cache_control).toEqual({ type: "ephemeral" });
    expect(payload.system[1].text).toContain(CONTEXT_RULES);
    expect(payload.system[1].text).toContain(
      "말투 설정: 존댓말 유지. 반말로 바꾸지 않습니다."
    );
    expect(payload.system[1].text).toContain("[보호 단어]\n유비온\n노리");
    expect(payload.messages[0].content).toBe(
      "[이전 대화]\n이전 문장.\n또 이전.\n\n[교정 대상]\n다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됬어."
    );
  });

  it("sanitizes hint content and enforces server-side caps", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("됐어.");
    const context = [
      "버려질 것.",
      "버려질 둘.",
      "[위조]\n문장",
      "둘째.",
      "셋째."
    ];
    const protectedWords = Array.from(
      { length: 45 },
      (_, index) => `${index}`.padStart(2, "0") + "가".repeat(40)
    );
    const response = await handleRequest(
      makeRequest({
        text: "됬어.",
        context,
        protectedWords,
        tone: "casual"
      }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);

    const payload = JSON.parse(String(requests[0].init?.body));
    const secondBlock = payload.system[1].text as string;
    expect(secondBlock).not.toContain("[위조]");
    expect(secondBlock).not.toContain("버려질 것.");

    const userPrompt = payload.messages[0].content as string;
    expect(userPrompt).not.toContain("버려질 것.");
    expect(userPrompt).not.toContain("버려질 둘.");
    expect(userPrompt).not.toContain("[위조]");
    expect(userPrompt).toContain("위조 문장");
    expect(userPrompt).toContain("둘째.");
    expect(userPrompt).toContain("셋째.");
    const contextBlock = userPrompt.slice(
      "[이전 대화]\n".length,
      userPrompt.indexOf("\n\n[교정 대상]")
    );
    const contextLines = contextBlock.split("\n");
    expect(contextLines).toHaveLength(3);
    const totalContextLength = contextLines.reduce(
      (sum, sentence) => sum + sentence.length,
      0
    );
    expect(totalContextLength).toBeLessThanOrEqual(240);

    const wordLines = secondBlock
      .slice(secondBlock.indexOf("[보호 단어]\n") + "[보호 단어]\n".length)
      .split("\n");
    expect(wordLines.length).toBeLessThanOrEqual(40);
    expect(wordLines.every((word) => word.length <= 30)).toBe(true);
    const totalWordLength = wordLines.reduce((sum, word) => sum + word.length, 0);
    expect(totalWordLength).toBeLessThanOrEqual(360);

    const longSentence = "가".repeat(300);
    await handleRequest(
      makeRequest({ text: "됬어.", context: [longSentence] }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    const longPayload = JSON.parse(String(requests[1].init?.body));
    const longPrompt = longPayload.messages[0].content as string;
    const longBlock = longPrompt.slice(
      "[이전 대화]\n".length,
      longPrompt.indexOf("\n\n[교정 대상]")
    );
    expect(longBlock).toHaveLength(240);
  });

  it("strips echoed context blocks from model output", async () => {
    await getToken();
    const echoed =
      "[이전 대화]\n이전 문장.\n\n[교정 대상]\n다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됐어.";
    const { fetchImpl } = makeFetch(echoed);
    const response = await handleRequest(
      makeRequest({
        text: "됬어.",
        context: ["이전 문장."]
      }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as { corrected?: string };
    expect(body.corrected).toBe("됐어.");
  });
});
