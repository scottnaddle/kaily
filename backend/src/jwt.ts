const encoder = new TextEncoder();

export interface JwtClaims {
  sub: string;
  plan: "trial" | "pro" | "legacy";
  exp: number;
  iat?: number;
  dailyLimit: number;
  monthlyLimit: number;
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlToBytes(value: string): Uint8Array | null {
  const padded = value.replace(/-/g, "+").replace(/_/g, "/");
  const padLength = (4 - (padded.length % 4)) % 4;
  try {
    const binary = atob(padded + "=".repeat(padLength));
    const bytes = new Uint8Array(binary.length);
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index);
    }
    return bytes;
  } catch {
    return null;
  }
}

function utf8ToBase64Url(value: string): string {
  return bytesToBase64Url(encoder.encode(value));
}

function base64UrlToUtf8(value: string): string | null {
  const bytes = base64UrlToBytes(value);
  if (!bytes) {
    return null;
  }
  try {
    return new TextDecoder().decode(bytes);
  } catch {
    return null;
  }
}

async function hmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

export function looksLikeJwt(token: string): boolean {
  const parts = token.split(".");
  return parts.length === 3 && parts.every((part) => part.length > 0);
}

export async function signJwt(claims: JwtClaims, secret: string): Promise<string> {
  if (secret.length === 0) {
    throw new Error("JWT secret must not be empty");
  }
  const header = utf8ToBase64Url(JSON.stringify({ alg: "HS256", typ: "JWT" }));
  const payload = utf8ToBase64Url(JSON.stringify(claims));
  const signingInput = `${header}.${payload}`;
  const key = await hmacKey(secret);
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(signingInput));
  return `${signingInput}.${bytesToBase64Url(new Uint8Array(signature))}`;
}

export async function verifyJwt(
  token: string,
  secret: string,
  nowSeconds: number = Math.floor(Date.now() / 1000)
): Promise<JwtClaims | null> {
  if (!looksLikeJwt(token) || secret.length === 0) {
    return null;
  }
  const [headerPart, payloadPart, signaturePart] = token.split(".");
  const headerJson = base64UrlToUtf8(headerPart);
  const payloadJson = base64UrlToUtf8(payloadPart);
  const signature = base64UrlToBytes(signaturePart);
  if (!headerJson || !payloadJson || !signature) {
    return null;
  }

  let header: { alg?: unknown; typ?: unknown };
  let payload: Record<string, unknown>;
  try {
    header = JSON.parse(headerJson) as { alg?: unknown; typ?: unknown };
    payload = JSON.parse(payloadJson) as Record<string, unknown>;
  } catch {
    return null;
  }
  if (header.alg !== "HS256") {
    return null;
  }

  const key = await hmacKey(secret);
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    signature,
    encoder.encode(`${headerPart}.${payloadPart}`)
  );
  if (!valid) {
    return null;
  }

  const plan = payload.plan;
  const sub = payload.sub;
  const exp = payload.exp;
  const dailyLimit = payload.dailyLimit;
  const monthlyLimit = payload.monthlyLimit;
  if (
    (plan !== "trial" && plan !== "pro" && plan !== "legacy") ||
    typeof sub !== "string" ||
    sub.length === 0 ||
    typeof exp !== "number" ||
    !Number.isFinite(exp) ||
    typeof dailyLimit !== "number" ||
    typeof monthlyLimit !== "number"
  ) {
    return null;
  }
  if (exp <= nowSeconds) {
    return null;
  }

  return {
    sub,
    plan,
    exp,
    iat: typeof payload.iat === "number" ? payload.iat : undefined,
    dailyLimit,
    monthlyLimit
  };
}

export async function sha256Hex(value: string | Uint8Array): Promise<string> {
  const bytes = typeof value === "string" ? encoder.encode(value) : value;
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export function decodeBase64UrlJson(value: string): Record<string, unknown> | null {
  const json = base64UrlToUtf8(value);
  if (!json) {
    return null;
  }
  try {
    const parsed: unknown = JSON.parse(json);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return null;
    }
    return parsed as Record<string, unknown>;
  } catch {
    return null;
  }
}

export function decodeBase64UrlBytes(value: string): Uint8Array | null {
  return base64UrlToBytes(value);
}
