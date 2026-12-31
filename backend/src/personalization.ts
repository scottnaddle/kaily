import type { PersonalizationHints, TonePreference } from "./prompt";

export const MAX_RECENT_SENTENCES = 3;
export const MAX_CONTEXT_CHARACTERS = 240;
export const MAX_PROTECTED_WORDS = 40;
export const MAX_PROTECTED_WORD_CHARACTERS = 30;
export const MAX_PROFILE_CHARACTERS = 360;

const VALID_TONES: readonly TonePreference[] = ["auto", "casual", "polite"];

function sanitize(raw: string): string {
  return raw
    .replace(/[\r\n\u2028\u2029]+/g, " ")
    .replace(/[\u0000-\u001F\u007F]/g, "")
    .replace(/[\[\]]/g, "")
    .trim();
}

export function normalizeSentences(raw: unknown): string[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  let sentences = raw
    .filter((item): item is string => typeof item === "string")
    .map(sanitize)
    .filter((sentence) => sentence.length > 0);

  if (sentences.length > MAX_RECENT_SENTENCES) {
    sentences = sentences.slice(-MAX_RECENT_SENTENCES);
  }

  while (sentences.length > 1) {
    const total = sentences.reduce((sum, sentence) => sum + sentence.length, 0);
    if (total <= MAX_CONTEXT_CHARACTERS) {
      break;
    }
    sentences.shift();
  }

  if (sentences.length === 1 && sentences[0].length > MAX_CONTEXT_CHARACTERS) {
    sentences[0] = sentences[0].slice(-MAX_CONTEXT_CHARACTERS);
  }

  return sentences.filter((sentence) => sentence.length > 0);
}

export function normalizeProtectedWords(raw: unknown): string[] {
  if (!Array.isArray(raw)) {
    return [];
  }

  const words: string[] = [];
  for (const item of raw) {
    if (typeof item !== "string") {
      continue;
    }
    let word = sanitize(item);
    if (!word) {
      continue;
    }
    if (word.length > MAX_PROTECTED_WORD_CHARACTERS) {
      word = word.slice(0, MAX_PROTECTED_WORD_CHARACTERS);
    }
    if (!word) {
      continue;
    }
    words.push(word);
    if (words.length >= MAX_PROTECTED_WORDS) {
      break;
    }
  }

  while (words.length > 0) {
    const total = words.reduce((sum, word) => sum + word.length, 0);
    if (total <= MAX_PROFILE_CHARACTERS) {
      break;
    }
    words.pop();
  }

  return words;
}

export function normalizeTone(raw: unknown): TonePreference {
  if (typeof raw === "string" && (VALID_TONES as readonly string[]).includes(raw)) {
    return raw as TonePreference;
  }
  return "auto";
}

export function parsePersonalizationHints(input: {
  context?: unknown;
  protectedWords?: unknown;
  tone?: unknown;
}): PersonalizationHints | null {
  const recentSentences = normalizeSentences(input.context);
  const protectedWords = normalizeProtectedWords(input.protectedWords);
  const tone = normalizeTone(input.tone);

  if (
    recentSentences.length === 0 &&
    protectedWords.length === 0 &&
    tone === "auto"
  ) {
    return null;
  }

  return { recentSentences, protectedWords, tone };
}
