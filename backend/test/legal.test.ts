import { describe, expect, it, vi } from "vitest";
import type { Env, FetchLike } from "../src/env";
import { handleRequest } from "../src/index";

function makeRequest(path: string, method = "GET"): Request {
  return new Request(`https://proxy.example${path}`, { method });
}

describe("public HTML pages", () => {
  it("GET /privacy returns public Korean HTML without internal markers", async () => {
    const fetchSpy = vi.fn();
    const response = await handleRequest(
      makeRequest("/privacy"),
      {} as unknown as Env,
      fetchSpy as unknown as FetchLike
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Type")).toContain("text/html");
    expect(response.headers.get("Content-Type")).toContain("utf-8");
    const body = await response.text();
    expect(body).toContain("개인정보 처리방침");
    expect(body).toContain("Google");
    expect(body).toContain("OpenAI");
    expect(body).toContain("Anthropic");
    expect(body).toContain("직접");
    expect(body).toContain("시행일: 2027-01-02");
    expect(body).toContain("scott@naddle.net");
    expect(body).toContain("유인식");
    expect(body).not.toContain("확인 필요");
    expect(body).not.toContain("게시 전 메모");
    expect(body).not.toContain("작성 참고");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("GET /terms returns public Korean HTML including Apple EULA mention", async () => {
    const fetchSpy = vi.fn();
    const response = await handleRequest(
      makeRequest("/terms"),
      {} as unknown as Env,
      fetchSpy as unknown as FetchLike
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Type")).toContain("text/html");
    const body = await response.text();
    expect(body).toContain("이용약관");
    expect(body).toContain("Google");
    expect(body).toContain("OpenAI");
    expect(body).toContain("Anthropic");
    expect(body).toContain("직접");
    expect(body).toContain("Apple");
    expect(body).toContain("Licensed Application End User License Agreement");
    expect(body).toContain("시행일: 2027-01-02");
    expect(body).toContain("scott@naddle.net");
    expect(body).not.toContain("확인 필요");
    expect(body).not.toContain("게시 전 메모");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("GET /support returns help page with contact and API key links", async () => {
    const fetchSpy = vi.fn();
    const response = await handleRequest(
      makeRequest("/support"),
      {} as unknown as Env,
      fetchSpy as unknown as FetchLike
    );
    expect(response.status).toBe(200);
    expect(response.headers.get("Content-Type")).toContain("text/html");
    const body = await response.text();
    expect(body).toContain("KAILY 지원");
    expect(body).toContain("scott@naddle.net");
    expect(body).toContain("https://aistudio.google.com/apikey");
    expect(body).toContain("https://platform.openai.com/api-keys");
    expect(body).toContain("https://console.anthropic.com/settings/keys");
    expect(body).toContain("/privacy");
    expect(body).toContain("/terms");
    expect(body).not.toContain("확인 필요");
    expect(body).not.toContain("게시 전 메모");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("keeps existing routes and method handling unchanged", async () => {
    const fetchSpy = vi.fn();
    const postPrivacy = await handleRequest(
      makeRequest("/privacy", "POST"),
      {} as unknown as Env,
      fetchSpy as unknown as FetchLike
    );
    expect(postPrivacy.status).toBe(404);
    const health = await handleRequest(
      makeRequest("/health"),
      { ANTHROPIC_MODEL: "claude-haiku-5-5" } as unknown as Env,
      fetchSpy as unknown as FetchLike
    );
    expect(health.status).toBe(200);
    expect(fetchSpy).not.toHaveBeenCalled();
  });
});
