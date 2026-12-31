import { clean, isValid } from "./anthropic";
import type { FetchLike } from "./env";
import {
  buildSystemPrompt,
  buildUserPromptWithHints,
  type PersonalizationHints
} from "./prompt";

export const DEFAULT_GEMINI_MODEL = "gemini-3.5-flash-lite";

export interface GeminiCallOptions {
  apiKey: string;
  model?: string;
  text: string;
  fetchImpl: FetchLike;
  personalization?: PersonalizationHints | null;
  systemPrompt?: string;
  userPrompt?: string;
  maxTokens?: number;
  validateCorrection?: boolean;
}

export interface GeminiCallResult {
  corrected: string;
  inputTokens: number;
  outputTokens: number;
}

export class GeminiRequestError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = "GeminiRequestError";
    this.status = status;
  }
}

export function geminiEndpoint(model: string): string {
  return `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
}

interface GeminiPart {
  text?: string;
}

interface GeminiResponse {
  candidates?: Array<{
    content?: {
      parts?: GeminiPart[];
    };
  }>;
  usageMetadata?: {
    promptTokenCount?: number;
    candidatesTokenCount?: number;
  };
}

export async function callGemini(options: GeminiCallOptions): Promise<GeminiCallResult> {
  const original = options.text.trim();
  const model =
    options.model && options.model.trim().length > 0
      ? options.model.trim()
      : DEFAULT_GEMINI_MODEL;

  const hints = options.personalization ?? null;
  const usesCustomPrompt =
    options.systemPrompt !== undefined || options.userPrompt !== undefined;
  const systemPrompt = usesCustomPrompt
    ? (options.systemPrompt ?? buildSystemPrompt(null))
    : buildSystemPrompt(hints);
  const userPrompt = usesCustomPrompt
    ? (options.userPrompt ?? original)
    : buildUserPromptWithHints(original, hints);

  const body = {
    systemInstruction: {
      parts: [{ text: systemPrompt }]
    },
    contents: [
      {
        role: "user",
        parts: [{ text: userPrompt }]
      }
    ],
    generationConfig: {
      temperature: 0,
      maxOutputTokens: options.maxTokens ?? 1024,
      thinkingConfig: {
        thinkingLevel: "minimal"
      }
    }
  };

  const response = await options.fetchImpl(
    `${geminiEndpoint(model)}?key=${encodeURIComponent(options.apiKey)}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json"
      },
      body: JSON.stringify(body)
    }
  );

  if (!response.ok) {
    throw new GeminiRequestError(
      response.status,
      `Gemini request failed with HTTP ${response.status}`
    );
  }

  const decoded = (await response.json()) as GeminiResponse;
  const rawText = (decoded.candidates?.[0]?.content?.parts ?? [])
    .map((part) => part.text ?? "")
    .join("");

  const cleaned = clean(
    rawText,
    original,
    !usesCustomPrompt && (hints?.recentSentences.length ?? 0) > 0
  );
  const shouldValidate = options.validateCorrection ?? !usesCustomPrompt;
  const corrected = shouldValidate
    ? isValid(original, cleaned)
      ? cleaned
      : original
    : cleaned;

  return {
    corrected,
    inputTokens: decoded.usageMetadata?.promptTokenCount ?? 0,
    outputTokens: decoded.usageMetadata?.candidatesTokenCount ?? 0
  };
}
