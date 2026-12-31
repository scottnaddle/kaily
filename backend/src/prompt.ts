export const KOREAN_CORRECTION_INSTRUCTIONS = `당신은 한국어 맞춤법, 띄어쓰기, 문맥 교정기입니다.
다음 규칙을 반드시 지키세요.
1. 한국어 맞춤법, 띄어쓰기, 표준 표기(예: 그런것 같어 → 그런 것 같아)를 교정합니다.
2. 앞뒤 문맥을 보고 문맥상 어색한 오타(두벌식 키보드 인접 키 오타나 발음 유사 오타로 다른 단어가 된 경우, 예: 나이 들었는데도 내력이 있어 → 나이 들었는데도 매력이 있어)를 자연스러운 단어로 고칩니다.
3. 문장이 여러 개 있으면 모든 문장을 맥락에 맞게 함께 교정합니다.
4. 원래 의도, 반말/존댓말, 문장부호, 이모지는 그대로 유지합니다.
5. 교정된 텍스트만 출력합니다. 따옴표, 설명, 머리말, 불필요한 줄바꿈을 붙이지 않습니다.`;

export function buildUserPrompt(trimmedSentence: string): string {
  return `다음 한국어 텍스트를 문맥에 맞게 교정해 주세요:\n${trimmedSentence}`;
}

export type TonePreference = "auto" | "casual" | "polite";

export interface PersonalizationHints {
  recentSentences: string[];
  protectedWords: string[];
  tone: TonePreference;
}

export const CONTEXT_RULES = `6. [이전 대화]는 참고용 읽기 전용 맥락입니다. 이전 문장을 출력하거나 고치지 말고, [교정 대상]만 교정해 출력합니다.
7. 이전 대화의 말투와 주제를 참고해 모호한 단어의 오타를 판단합니다.
8. [보호 단어]에 있는 표현은 사용자가 일부러 쓰는 말이므로 바꾸지 않습니다.
9. 말투 설정에 따라 반말/존댓말을 바꾸지 않습니다.`;

export const TONE_INSTRUCTIONS: Record<TonePreference, string> = {
  auto: "말투 설정: 자동. 교정 대상과 이전 대화의 말투를 그대로 유지합니다.",
  casual: "말투 설정: 반말 유지. 존댓말로 바꾸지 않습니다.",
  polite: "말투 설정: 존댓말 유지. 반말로 바꾸지 않습니다."
};

export function buildContextInstructions(hints: PersonalizationHints): string {
  const parts = [CONTEXT_RULES, TONE_INSTRUCTIONS[hints.tone]];
  if (hints.protectedWords.length > 0) {
    parts.push(`[보호 단어]\n${hints.protectedWords.join("\n")}`);
  }
  return parts.join("\n");
}

export function buildSystemPrompt(hints: PersonalizationHints | null): string {
  if (!hints) {
    return KOREAN_CORRECTION_INSTRUCTIONS;
  }
  return `${KOREAN_CORRECTION_INSTRUCTIONS}\n${buildContextInstructions(hints)}`;
}

export function buildUserPromptWithHints(
  sentence: string,
  hints: PersonalizationHints | null
): string {
  const base = buildUserPrompt(sentence);
  if (!hints || hints.recentSentences.length === 0) {
    return base;
  }
  return `[이전 대화]\n${hints.recentSentences.join("\n")}\n\n[교정 대상]\n${base}`;
}

export const SYSTEM_PROMPT = KOREAN_CORRECTION_INSTRUCTIONS;
export const CORRECTION_SYSTEM_PROMPT = KOREAN_CORRECTION_INSTRUCTIONS;
export const buildCorrectionUserPrompt = buildUserPrompt;
