import type { FetchLike } from "./env";
import {
  buildContextInstructions,
  buildUserPrompt,
  buildUserPromptWithHints,
  KOREAN_CORRECTION_INSTRUCTIONS,
  type PersonalizationHints
} from "./prompt";

export const ANTHROPIC_ENDPOINT = "https://api.anthropic.com/v1/messages";
export const ANTHROPIC_VERSION = "2023-06-01";
export const DEFAULT_ANTHROPIC_MODEL = "claude-haiku-5-5";

export interface AnthropicCallOptions {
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

export interface AnthropicCallResult {
  corrected: string;
  inputTokens: number;
  outputTokens: number;
}

export class AnthropicRequestError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.name = "AnthropicRequestError";
    this.status = status;
  }
}

function stripEchoedContext(output: string): string {
  const marker = "[교정 대상]";
  const index = output.indexOf(marker);
  if (index < 0) {
    return output;
  }
  let text = output.slice(index + marker.length).trim();
  const prefix = "다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:";
  if (text.startsWith(prefix)) {
    text = text.slice(prefix.length).replace(/^\n/, "").trim();
  }
  return text;
}

export function clean(raw: string, original: string, stripContext = false): string {
  let text = raw.trim();
  text = stripCodeFences(text);
  text = text.trim();
  if (stripContext) {
    text = stripEchoedContext(text).trim();
  }
  text = stripSurroundingQuotes(text, original);
  return text.trim();
}

function stripCodeFences(from: string): string {
  let result = from;
  const fence = "```";
  if (!result.startsWith(fence) || !result.endsWith(fence) || result.length < 6) {
    return result;
  }
  result = result.slice(3, result.length - 3);

  const newlineIndex = result.indexOf("\n");
  if (newlineIndex >= 0) {
    const firstLine = result.slice(0, newlineIndex).trim();
    if (firstLine.length > 0 && /^[A-Za-z0-9_+\-#.]+$/.test(firstLine)) {
      result = result.slice(newlineIndex + 1);
    }
  }
  return result.trim();
}

function stripSurroundingQuotes(text: string, original: string): string {
  const quotePairs: Array<[string, string]> = [
    ['"', '"'],
    ["'", "'"],
    ["\u201C", "\u201D"],
    ["\u2018", "\u2019"],
    ["「", "」"]
  ];
  for (const [open, close] of quotePairs) {
    if (isWrapped(text, open, close) && !isWrapped(original, open, close)) {
      return text.slice(1, -1);
    }
  }
  return text;
}

function isWrapped(text: string, open: string, close: string): boolean {
  return text.length >= 2 && text.startsWith(open) && text.endsWith(close);
}

export function isValid(original: string, corrected: string): boolean {
  if (corrected.length === 0) {
    return false;
  }
  const originalLength = original.length;
  const correctedLength = corrected.length;
  const drift = Math.abs(correctedLength - originalLength);
  const denominator = Math.max(originalLength, 1);
  if (drift / denominator > 0.3) {
    return false;
  }
  if (!/[\r\n]/.test(original) && /[\r\n]/.test(corrected)) {
    return false;
  }
  return true;
}

interface AnthropicContentBlock {
  type?: string;
  text?: string;
}

interface AnthropicResponse {
  content?: AnthropicContentBlock[];
  usage?: {
    input_tokens?: number;
    output_tokens?: number;
  };
}

export async function callAnthropic(
  options: AnthropicCallOptions
): Promise<AnthropicCallResult> {
  const original = options.text.trim();
  const model =
    options.model && options.model.trim().length > 0
      ? options.model.trim()
      : DEFAULT_ANTHROPIC_MODEL;

  const hints = options.personalization ?? null;
  const usesCustomPrompt =
    options.systemPrompt !== undefined || options.userPrompt !== undefined;
  const body = usesCustomPrompt
    ? {
        model,
        max_tokens: options.maxTokens ?? 1024,
        system: options.systemPrompt ?? KOREAN_CORRECTION_INSTRUCTIONS,
        messages: [
          {
            role: "user",
            content: options.userPrompt ?? buildUserPrompt(original)
          }
        ],
        thinking: {
          type: "disabled"
        }
      }
    : hints
      ? {
          model,
          max_tokens: 1024,
          system: [
            {
              type: "text",
              text: KOREAN_CORRECTION_INSTRUCTIONS,
              cache_control: { type: "ephemeral" }
            },
            {
              type: "text",
              text: buildContextInstructions(hints),
              cache_control: { type: "ephemeral" }
            }
          ],
          messages: [
            {
              role: "user",
              content: buildUserPromptWithHints(original, hints)
            }
          ],
          thinking: {
            type: "disabled"
          }
        }
      : {
          model,
          max_tokens: 1024,
          system: KOREAN_CORRECTION_INSTRUCTIONS,
          messages: [
            {
              role: "user",
              content: buildUserPrompt(original)
            }
          ],
          thinking: {
            type: "disabled"
          }
        };

  const response = await options.fetchImpl(ANTHROPIC_ENDPOINT, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "x-api-key": options.apiKey,
      "anthropic-version": ANTHROPIC_VERSION
    },
    body: JSON.stringify(body)
  });

  if (!response.ok) {
    throw new AnthropicRequestError(
      response.status,
      `Anthropic request failed with HTTP ${response.status}`
    );
  }

  const decoded = (await response.json()) as AnthropicResponse;
  const rawText = (decoded.content ?? [])
    .filter((block) => block.type === "text")
    .map((block) => block.text ?? "")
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
    inputTokens: decoded.usage?.input_tokens ?? 0,
    outputTokens: decoded.usage?.output_tokens ?? 0
  };
}
