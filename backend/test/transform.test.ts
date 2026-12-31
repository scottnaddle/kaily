import { describe, expect, it } from "vitest";
import { signBetaToken } from "../src/auth";
import type { Env, FetchLike } from "../src/env";
import { handleRequest } from "../src/index";
import { KOREAN_CORRECTION_INSTRUCTIONS } from "../src/prompt";
import {
  EMOJI_INSTRUCTION,
  LANGUAGE_PROMPT_NAMES,
  MAX_TRANSFORM_INPUT_CHARS,
  MAX_TRANSFORM_REQUEST_CODEPOINTS,
  OUTPUT_ONLY_INSTRUCTION,
  STYLE_INSTRUCTIONS,
  buildTransformSystemPrompt,
  buildTransformUserPrompt,
  cappedTransformInput,
  type StylePreset,
  type TranslationLanguage
} from "../src/transform";

const BETA_SECRET = "test-beta-secret";
const USER_ID = "user-transform-123";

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

let token = "";

async function getToken(): Promise<string> {
  if (!token) {
    token = await signBetaToken(USER_ID, BETA_SECRET);
  }
  return token;
}

function makeRequest(
  path: string,
  body: unknown,
  options: { authorized?: boolean } = {}
): Request {
  const headers: Record<string, string> = {
    "Content-Type": "application/json"
  };
  if (options.authorized !== false) {
    headers.Authorization = `Bearer ${token}`;
  }
  return new Request(`https://proxy.example${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body)
  });
}

function makeAnthropicResponse(text: string): Response {
  return new Response(
    JSON.stringify({
      content: [{ type: "text", text }],
      usage: { input_tokens: 12, output_tokens: 7 }
    }),
    { status: 200, headers: { "Content-Type": "application/json" } }
  );
}

function makeFetch(result: string) {
  const requests: Array<{ url: string; init?: RequestInit }> = [];
  const fetchImpl: FetchLike = async (input, init) => {
    const url = typeof input === "string" ? input : input.url;
    requests.push({ url, init });
    return makeAnthropicResponse(result);
  };
  return { fetchImpl, requests };
}

function anthropicPayload(init?: RequestInit): {
  model: string;
  max_tokens: number;
  system: string;
  messages: Array<{ role: string; content: string }>;
  thinking: { type: string };
} {
  return JSON.parse(String(init?.body));
}

describe("/v1/transform", () => {
  it("requires authentication", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("변환됨");
    const response = await handleRequest(
      makeRequest(
        "/v1/transform",
        { text: "안녕하세요.", mode: "correct" },
        { authorized: false }
      ),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(401);
    expect(requests).toHaveLength(0);
  });

  it("validates the request body", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("변환됨");
    const env = makeEnv(new InMemoryKV());

    const invalidBodies: unknown[] = [
      { mode: "correct" },
      { text: "   ", mode: "correct" },
      { text: "가".repeat(MAX_TRANSFORM_REQUEST_CODEPOINTS + 1), mode: "correct" },
      { text: "안녕하세요." },
      { text: "안녕하세요.", mode: "unknown" },
      { text: "안녕하세요.", mode: "style", style: "unknown" },
      { text: "안녕하세요.", mode: "translate", language: "unknown" },
      { text: "안녕하세요.", mode: "correct", emojify: "yes" }
    ];

    for (const body of invalidBodies) {
      const response = await handleRequest(
        makeRequest("/v1/transform", body),
        env,
        fetchImpl
      );
      expect(response.status, JSON.stringify(body)).toBe(400);
    }
    expect(requests).toHaveLength(0);
  });

  it("counts Unicode code points for emoji-heavy input", async () => {
    await getToken();
    const emojiText = "😀".repeat(600);
    expect(emojiText.length).toBe(1200);
    expect(Array.from(emojiText).length).toBe(600);

    const capped = cappedTransformInput(emojiText);
    expect(capped).toBe("😀".repeat(MAX_TRANSFORM_INPUT_CHARS));
    expect(Array.from(capped).length).toBe(MAX_TRANSFORM_INPUT_CHARS);

    const { fetchImpl, requests } = makeFetch("😀".repeat(10));
    const response = await handleRequest(
      makeRequest("/v1/transform", { text: emojiText, mode: "correct" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    expect(requests).toHaveLength(1);
    const payload = anthropicPayload(requests[0].init);
    expect(payload.messages[0].content).toBe(buildTransformUserPrompt(emojiText));

    const { fetchImpl: rejectFetch, requests: rejectRequests } = makeFetch("ok");
    const tooLong = await handleRequest(
      makeRequest("/v1/transform", {
        text: "😀".repeat(MAX_TRANSFORM_REQUEST_CODEPOINTS + 1),
        mode: "correct"
      }),
      makeEnv(new InMemoryKV()),
      rejectFetch
    );
    expect(tooLong.status).toBe(400);
    expect(rejectRequests).toHaveLength(0);
  });

  it("builds the correct mode prompt and returns the success shape", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("됐어.");
    const response = await handleRequest(
      makeRequest("/v1/transform", { text: "됬어.", mode: "correct" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as {
      result?: string;
      usage?: { dailyUsed?: number; dailyLimit?: number };
    };
    expect(body.result).toBe("됐어.");
    expect(body.usage?.dailyUsed).toBe(1);
    expect(body.usage?.dailyLimit).toBe(250);

    expect(requests).toHaveLength(1);
    const payload = anthropicPayload(requests[0].init);
    expect(payload.max_tokens).toBe(1024);
    expect(payload.thinking).toEqual({ type: "disabled" });
    expect(payload.system).toBe(
      buildTransformSystemPrompt({
        mode: "correct",
        style: "business",
        language: "english",
        emojify: false
      })
    );
    expect(payload.system).toContain("맞춤법");
    expect(payload.system).toContain("띄어쓰기");
    expect(payload.system).toContain("문법");
    expect(payload.system).toContain("어색한 표현");
    expect(payload.system).toContain(OUTPUT_ONLY_INSTRUCTION);
    expect(payload.system.endsWith(OUTPUT_ONLY_INSTRUCTION)).toBe(true);
    expect(payload.system).not.toContain(EMOJI_INSTRUCTION);
    expect(payload.messages).toEqual([
      { role: "user", content: buildTransformUserPrompt("됬어.") }
    ]);
    expect(payload.messages[0].content).toBe("[변환 대상]\n됬어.");
  });

  it("builds every style preset prompt", async () => {
    await getToken();
    const presets = Object.keys(STYLE_INSTRUCTIONS) as StylePreset[];
    for (const style of presets) {
      const { fetchImpl, requests } = makeFetch("스타일 변환");
      const response = await handleRequest(
        makeRequest("/v1/transform", {
          text: "안녕하세요.",
          mode: "style",
          style
        }),
        makeEnv(new InMemoryKV()),
        fetchImpl
      );
      expect(response.status).toBe(200);
      const payload = anthropicPayload(requests[0].init);
      expect(payload.system).toContain(STYLE_INSTRUCTIONS[style]);
      expect(payload.system).toContain("의미와 언어는 유지");
      expect(payload.system.endsWith(OUTPUT_ONLY_INSTRUCTION)).toBe(true);
    }
  });

  it("defaults the style preset to business", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("스타일 변환");
    await handleRequest(
      makeRequest("/v1/transform", { text: "안녕하세요.", mode: "style" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    const payload = anthropicPayload(requests[0].init);
    expect(payload.system).toContain(STYLE_INSTRUCTIONS.business);
  });

  it("builds every translation language prompt", async () => {
    await getToken();
    const languages = Object.keys(LANGUAGE_PROMPT_NAMES) as TranslationLanguage[];
    for (const language of languages) {
      const { fetchImpl, requests } = makeFetch("translated");
      const response = await handleRequest(
        makeRequest("/v1/transform", {
          text: "안녕하세요.",
          mode: "translate",
          language
        }),
        makeEnv(new InMemoryKV()),
        fetchImpl
      );
      expect(response.status).toBe(200);
      const payload = anthropicPayload(requests[0].init);
      expect(payload.system).toContain("번역");
      expect(payload.system).toContain(LANGUAGE_PROMPT_NAMES[language]);
      expect(payload.system).toContain("줄바꿈");
      expect(payload.system.endsWith(OUTPUT_ONLY_INSTRUCTION)).toBe(true);
    }
  });

  it("defaults the translation language to english", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("Hello.");
    await handleRequest(
      makeRequest("/v1/transform", { text: "안녕하세요.", mode: "translate" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    const payload = anthropicPayload(requests[0].init);
    expect(payload.system).toContain(LANGUAGE_PROMPT_NAMES.english);
  });

  it("adds and omits the emoji rule", async () => {
    await getToken();
    const env = makeEnv(new InMemoryKV());

    const withEmoji = makeFetch("안녕하세요 😊");
    await handleRequest(
      makeRequest("/v1/transform", {
        text: "안녕하세요.",
        mode: "correct",
        emojify: true
      }),
      env,
      withEmoji.fetchImpl
    );
    const emojiPayload = anthropicPayload(withEmoji.requests[0].init);
    expect(emojiPayload.system).toContain(EMOJI_INSTRUCTION);
    expect(emojiPayload.system).toContain("1~3개");

    const withoutEmoji = makeFetch("안녕하세요.");
    await handleRequest(
      makeRequest("/v1/transform", {
        text: "안녕하세요.",
        mode: "correct",
        emojify: false
      }),
      env,
      withoutEmoji.fetchImpl
    );
    const plainPayload = anthropicPayload(withoutEmoji.requests[0].init);
    expect(plainPayload.system).not.toContain(EMOJI_INSTRUCTION);
  });

  it("includes protected words and tone for non-translate modes", async () => {
    await getToken();
    const env = makeEnv(new InMemoryKV());

    const correct = makeFetch("유비온입니다.");
    await handleRequest(
      makeRequest("/v1/transform", {
        text: "유비온입니다.",
        mode: "correct",
        protectedWords: ["[위조]\n유비온", "노리"],
        tone: "polite"
      }),
      env,
      correct.fetchImpl
    );
    const correctPayload = anthropicPayload(correct.requests[0].init);
    expect(correctPayload.system).toContain("[보호 단어]\n위조 유비온\n노리");
    expect(correctPayload.system).toContain("존댓말 유지");

    const translate = makeFetch("Hello.");
    await handleRequest(
      makeRequest("/v1/transform", {
        text: "유비온입니다.",
        mode: "translate",
        protectedWords: ["유비온"],
        tone: "polite"
      }),
      env,
      translate.fetchImpl
    );
    const translatePayload = anthropicPayload(translate.requests[0].init);
    expect(translatePayload.system).toContain("[보호 단어]\n유비온");
    expect(translatePayload.system).not.toContain("존댓말 유지");
  });

  it("does not apply the correction skip filter", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("ㅋㅋㅋ");
    const response = await handleRequest(
      makeRequest("/v1/transform", { text: "ㅋㅋㅋ", mode: "correct" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    expect(requests).toHaveLength(1);
  });

  it("returns 502 when the model output is not acceptable", async () => {
    await getToken();
    const { fetchImpl } = makeFetch("");
    const response = await handleRequest(
      makeRequest("/v1/transform", { text: "안녕하세요.", mode: "correct" }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(502);
  });

  it("keeps /v1/correct working unchanged", async () => {
    await getToken();
    const { fetchImpl, requests } = makeFetch("됐어.");
    const response = await handleRequest(
      makeRequest("/v1/correct", { text: "됬어." }),
      makeEnv(new InMemoryKV()),
      fetchImpl
    );
    expect(response.status).toBe(200);
    const body = (await response.json()) as { corrected?: string };
    expect(body.corrected).toBe("됐어.");
    const payload = anthropicPayload(requests[0].init);
    expect(payload.system).toBe(KOREAN_CORRECTION_INSTRUCTIONS);
    expect(payload.messages[0].content).toBe(
      "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n됬어."
    );
  });
});
