const TRAILING_PUNCTUATION = new Set([".", "?", "!", "~", "。"]);

const JAMO_SET = new Set([
  "ㅋ", "ㅎ", "ㅠ", "ㅜ", "ㅇ", "ㄱ", "ㅅ", "ㄷ", "ㅈ", "ㅂ", "ㄴ", "ㅁ"
]);

const TRIVIAL_ACKNOWLEDGEMENTS = new Set([
  "응", "네", "예", "넵", "넹", "어", "웅", "음", "헉", "앗",
  "헐", "와", "굿", "오키", "감사", "고마워", "알겠어", "좋아", "안녕", "수고"
]);

const PUNCTUATION_OR_SYMBOL = /[\p{P}\p{S}]/u;
const WHITESPACE = /\s/u;

export function shouldSkipCorrection(text: string): boolean {
  const characters = Array.from(text.trim());
  while (characters.length > 0 && TRAILING_PUNCTUATION.has(characters[characters.length - 1])) {
    characters.pop();
  }
  const trimmed = characters.join("").trim();

  if (trimmed.length === 0) {
    return true;
  }

  const effectiveCharacters = Array.from(trimmed).filter(
    (character) => !WHITESPACE.test(character) && !PUNCTUATION_OR_SYMBOL.test(character)
  );
  if (
    effectiveCharacters.length > 0 &&
    effectiveCharacters.every((character) => JAMO_SET.has(character))
  ) {
    return true;
  }

  let hasHangulSyllable = false;
  let hasASCIILetter = false;
  for (const character of Array.from(trimmed)) {
    const codePoint = character.codePointAt(0) ?? 0;
    if (codePoint >= 0xac00 && codePoint <= 0xd7a3) {
      hasHangulSyllable = true;
    }
    if (
      (codePoint >= 0x41 && codePoint <= 0x5a) ||
      (codePoint >= 0x61 && codePoint <= 0x7a)
    ) {
      hasASCIILetter = true;
    }
  }
  if (!hasHangulSyllable && !hasASCIILetter) {
    return true;
  }

  if (TRIVIAL_ACKNOWLEDGEMENTS.has(trimmed)) {
    return true;
  }

  return false;
}
