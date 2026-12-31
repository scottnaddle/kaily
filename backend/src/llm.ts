import { callAnthropic, DEFAULT_ANTHROPIC_MODEL, type AnthropicCallOptions, type AnthropicCallResult } from "./anthropic";
import type { Env, FetchLike } from "./env";
import { callGemini, DEFAULT_GEMINI_MODEL } from "./gemini";

export type LlmProviderName = "gemini" | "anthropic";

export interface LlmCallOptions {
  env: Env;
  text: string;
  fetchImpl: FetchLike;
  personalization?: AnthropicCallOptions["personalization"];
  systemPrompt?: string;
  userPrompt?: string;
  maxTokens?: number;
  validateCorrection?: boolean;
}

export function resolveLlmProvider(env: Env): LlmProviderName | null {
  const explicit = env.LLM_PROVIDER?.trim().toLowerCase();
  if (explicit === "gemini" || explicit === "anthropic") {
    return explicit;
  }
  if (env.GEMINI_API_KEY && env.GEMINI_API_KEY.trim().length > 0) {
    return "gemini";
  }
  if (env.ANTHROPIC_API_KEY && env.ANTHROPIC_API_KEY.trim().length > 0) {
    return "anthropic";
  }
  return null;
}

export function modelFromEnv(env: Env): string {
  const provider = resolveLlmProvider(env);
  if (provider === "gemini") {
    return env.GEMINI_MODEL && env.GEMINI_MODEL.trim().length > 0
      ? env.GEMINI_MODEL.trim()
      : DEFAULT_GEMINI_MODEL;
  }
  return env.ANTHROPIC_MODEL && env.ANTHROPIC_MODEL.trim().length > 0
    ? env.ANTHROPIC_MODEL.trim()
    : DEFAULT_ANTHROPIC_MODEL;
}

export function llmApiKey(env: Env, provider: LlmProviderName): string | undefined {
  if (provider === "gemini") {
    const key = env.GEMINI_API_KEY?.trim();
    return key && key.length > 0 ? key : undefined;
  }
  const key = env.ANTHROPIC_API_KEY?.trim();
  return key && key.length > 0 ? key : undefined;
}

export async function callLlm(options: LlmCallOptions): Promise<AnthropicCallResult> {
  const provider = resolveLlmProvider(options.env);
  if (!provider) {
    throw new Error("No LLM provider configured");
  }
  const apiKey = llmApiKey(options.env, provider);
  if (!apiKey) {
    throw new Error("LLM API key is not configured");
  }

  if (provider === "gemini") {
    return callGemini({
      apiKey,
      model: modelFromEnv(options.env),
      text: options.text,
      fetchImpl: options.fetchImpl,
      personalization: options.personalization,
      systemPrompt: options.systemPrompt,
      userPrompt: options.userPrompt,
      maxTokens: options.maxTokens,
      validateCorrection: options.validateCorrection
    });
  }

  return callAnthropic({
    apiKey,
    model: modelFromEnv(options.env),
    text: options.text,
    fetchImpl: options.fetchImpl,
    personalization: options.personalization,
    systemPrompt: options.systemPrompt,
    userPrompt: options.userPrompt,
    maxTokens: options.maxTokens,
    validateCorrection: options.validateCorrection
  });
}
