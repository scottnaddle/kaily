import type { Env } from "./env";
import { decodeBase64UrlBytes, decodeBase64UrlJson, sha256Hex, signJwt } from "./jwt";
import {
  ecdsaDerToRaw,
  parseCertificate,
  parseSpki,
  type EcCurveName,
  type EcHashName,
  type X509Cert
} from "./x509";

export const TRIAL_DAYS = 7;
export const TRIAL_DAILY_LIMIT = 50;
export const TRIAL_MONTHLY_LIMIT = 350;
export const PRO_DAILY_LIMIT = 150;
export const PRO_MONTHLY_LIMIT = 3000;
export const PRO_JWT_TTL_SECONDS = 72 * 60 * 60;
export const TRIAL_TTL_SECONDS = TRIAL_DAYS * 24 * 60 * 60;
export const TRIAL_NEW_PER_IP_PER_DAY = 5;

export const PRO_MONTHLY_PRODUCT_ID = "com.moodlelab.koautocorrectkeyboard.pro.monthly";
export const PRO_YEARLY_PRODUCT_ID = "com.moodlelab.koautocorrectkeyboard.pro.yearly";
export const VALID_PRODUCT_IDS = [PRO_MONTHLY_PRODUCT_ID, PRO_YEARLY_PRODUCT_ID] as const;
export const DEFAULT_APPLE_BUNDLE_ID = "com.moodlelab.koautocorrectkeyboard";

export const APPLE_ROOT_CA_G3_SPKI_B64 =
  "MHYwEAYHKoZIzj0CAQYFK4EEACIDYgAEmOkvPUBypO2TInKBExzdEJXxxaNOcdwUFtkO5aYFKndke19OONO7HES1f/UftjJiXcnphFtPME8RWgD9WFgMpfUPLE0HRxN12peXl28xXO0rnXsgO9i5VNlemaQ6UQox";
export const APPLE_ROOT_CA_G3_SHA256 =
  "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";

const LEAF_APPLE_MARKER_OID = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_APPLE_MARKER_OID = "1.2.840.113635.100.6.2.1";

export const TRIAL_ENDED_MESSAGE =
  "이 기기의 7일 무료체험이 이미 종료되었습니다. 간편구독을 시작해 주세요.";
export const TRIAL_IP_LIMIT_MESSAGE =
  "오늘 이 네트워크에서 시작할 수 있는 무료체험 수를 초과했습니다. 내일 다시 시도해 주세요.";
export const INVALID_DEVICE_ID_MESSAGE = "유효한 기기 식별자가 필요합니다.";
export const APPLE_VERIFIER_SETUP_MESSAGE =
  "Apple 구독 검증이 아직 설정되지 않았습니다. APPLE_JWS_PUBLIC_KEY를 구성하거나 개발 환경에서 APPLE_ALLOW_UNVERIFIED_DEV_JWS=true를 사용하세요.";
export const INVALID_APPLE_TRANSACTION_MESSAGE =
  "앱스토어 구독 정보를 확인할 수 없습니다.";
export const SUBSCRIPTION_INACTIVE_MESSAGE =
  "구독이 만료되었거나 취소되었습니다.";

const UUID_PATTERN =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const encoder = new TextEncoder();

export type SubscriptionStatus = "active" | "grace" | "expired" | "revoked";
export type AppleEnvironment = "Sandbox" | "Production";

export interface TrustedRoot {
  spki: Uint8Array;
  certSha256Hex?: string;
}

export interface AppleVerifyOptions {
  trustedRoots?: TrustedRoot[];
  nowMs?: number;
  requireAppleMarkers?: boolean;
}

export interface TrialRecord {
  startedAt: number;
  expiresAt: number;
}

export interface StoredSubscription {
  originalTransactionId: string;
  productId: string;
  expiresAt: number;
  status: SubscriptionStatus;
  bundleId?: string;
  environment: AppleEnvironment;
  updatedAt: number;
  lastNotificationType?: string;
  lastNotificationSubtype?: string;
  lastSignedDate?: number;
}

export interface AppleTransactionClaims {
  originalTransactionId: string;
  productId: string;
  expiresDate: number;
  bundleId?: string;
  revocationDate?: number;
  environment: AppleEnvironment;
}

export interface JwsParts {
  header: Record<string, unknown>;
  payload: Record<string, unknown>;
  signingInput: string;
  signature: Uint8Array;
}

let testingTrustedRoots: TrustedRoot[] | null = null;

export function setAppleTrustedRootsForTesting(roots: TrustedRoot[] | null): void {
  testingTrustedRoots = roots;
}

export function isUuid(value: string): boolean {
  return UUID_PATTERN.test(value);
}

export function trialKvKey(deviceHash: string): string {
  return `trial:${deviceHash}`;
}

export function subscriptionKvKey(originalTransactionId: string): string {
  return `sub:${originalTransactionId}`;
}

export function expectedBundleId(env: Env): string {
  return env.APPLE_BUNDLE_ID && env.APPLE_BUNDLE_ID.trim().length > 0
    ? env.APPLE_BUNDLE_ID.trim()
    : DEFAULT_APPLE_BUNDLE_ID;
}

export function parseJws(jws: string): JwsParts | null {
  const parts = jws.split(".");
  if (parts.length !== 3 || parts.some((part) => part.length === 0)) {
    return null;
  }
  const header = decodeBase64UrlJson(parts[0]);
  const payload = decodeBase64UrlJson(parts[1]);
  const signature = decodeBase64UrlBytes(parts[2]);
  if (!header || !payload || !signature) {
    return null;
  }
  return {
    header,
    payload,
    signingInput: `${parts[0]}.${parts[1]}`,
    signature
  };
}

function decodeBase64(value: string): Uint8Array | null {
  const cleaned = value.replace(/\s+/g, "");
  if (cleaned.length === 0) {
    return null;
  }
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(cleaned)) {
    return null;
  }
  const unpadded = cleaned.replace(/=+$/g, "");
  if (unpadded.length === 0 || unpadded.length % 4 === 1) {
    return null;
  }
  const padded = unpadded + "=".repeat((4 - (unpadded.length % 4)) % 4);
  try {
    const binary = atob(padded);
    const bytes = new Uint8Array(binary.length);
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index);
    }
    return bytes;
  } catch {
    return null;
  }
}

function pemToSpki(pem: string): Uint8Array | null {
  const body = pem
    .replace(/-----BEGIN PUBLIC KEY-----/g, "")
    .replace(/-----END PUBLIC KEY-----/g, "")
    .replace(/\s+/g, "");
  return decodeBase64(body);
}

function bytesEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let difference = 0;
  for (let index = 0; index < a.length; index += 1) {
    difference |= a[index] ^ b[index];
  }
  return difference === 0;
}

function signatureRawForCoord(signature: Uint8Array, coordLen: number): Uint8Array | null {
  if (signature.length === coordLen * 2) {
    return signature;
  }
  return ecdsaDerToRaw(signature, coordLen);
}

async function verifyEcdsa(
  spki: Uint8Array,
  curve: EcCurveName,
  hash: EcHashName,
  data: Uint8Array,
  signature: Uint8Array
): Promise<boolean> {
  try {
    const key = await crypto.subtle.importKey(
      "spki",
      spki,
      { name: "ECDSA", namedCurve: curve },
      false,
      ["verify"]
    );
    return await crypto.subtle.verify(
      { name: "ECDSA", hash },
      key,
      signature,
      data
    );
  } catch {
    return false;
  }
}

async function verifyEs256(
  signingInput: string,
  signature: Uint8Array,
  publicKeyPem: string
): Promise<boolean> {
  const spki = pemToSpki(publicKeyPem);
  const jose = signatureRawForCoord(signature, 32);
  if (!spki || !jose) {
    return false;
  }
  return verifyEcdsa(
    spki,
    "P-256",
    "SHA-256",
    encoder.encode(signingInput),
    jose
  );
}

function defaultTrustedRoots(): TrustedRoot[] {
  const spki = decodeBase64(APPLE_ROOT_CA_G3_SPKI_B64);
  if (!spki) {
    return [];
  }
  return [{ spki, certSha256Hex: APPLE_ROOT_CA_G3_SHA256 }];
}

async function verifyX5cChain(
  parsed: JwsParts,
  opts: AppleVerifyOptions
): Promise<boolean> {
  if (parsed.header.alg !== "ES256") {
    return false;
  }
  const x5c = parsed.header.x5c;
  if (!Array.isArray(x5c) || x5c.length < 2 || x5c.length > 3) {
    return false;
  }
  const certDers: Uint8Array[] = [];
  for (const entry of x5c) {
    if (typeof entry !== "string" || entry.trim().length === 0) {
      return false;
    }
    const der = decodeBase64(entry);
    if (!der) {
      return false;
    }
    certDers.push(der);
  }
  const certs: X509Cert[] = [];
  for (const der of certDers) {
    const cert = parseCertificate(der);
    if (!cert) {
      return false;
    }
    certs.push(cert);
  }
  const leaf = certs[0];
  const intermediate = certs[1];
  const rootCert = certs.length === 3 ? certs[2] : null;

  const nowMs = opts.nowMs ?? Date.now();
  for (const cert of certs) {
    if (nowMs < cert.validityNotBefore || nowMs > cert.validityNotAfter) {
      return false;
    }
  }

  if (leaf.curve !== "P-256") {
    return false;
  }
  const jwsSignature = signatureRawForCoord(parsed.signature, 32);
  if (!jwsSignature) {
    return false;
  }
  const jwsVerified = await verifyEcdsa(
    leaf.spkiRaw,
    "P-256",
    "SHA-256",
    encoder.encode(parsed.signingInput),
    jwsSignature
  );
  if (!jwsVerified) {
    return false;
  }

  if (!bytesEqual(leaf.issuerRaw, intermediate.subjectRaw)) {
    return false;
  }
  const leafSignature = ecdsaDerToRaw(leaf.signatureDer, intermediate.coordLen);
  if (!leafSignature) {
    return false;
  }
  const leafVerified = await verifyEcdsa(
    intermediate.spkiRaw,
    intermediate.curve,
    leaf.sigHash,
    leaf.tbsRaw,
    leafSignature
  );
  if (!leafVerified) {
    return false;
  }

  const trustedRoots = opts.trustedRoots ?? testingTrustedRoots ?? defaultTrustedRoots();
  let matchedRoot: TrustedRoot | null = null;
  for (const root of trustedRoots) {
    const rootKey = parseSpki(root.spki);
    if (!rootKey) {
      continue;
    }
    const intermediateSignature = ecdsaDerToRaw(
      intermediate.signatureDer,
      rootKey.coordLen
    );
    if (!intermediateSignature) {
      continue;
    }
    const rootVerified = await verifyEcdsa(
      root.spki,
      rootKey.curve,
      intermediate.sigHash,
      intermediate.tbsRaw,
      intermediateSignature
    );
    if (rootVerified) {
      matchedRoot = root;
      break;
    }
  }
  if (!matchedRoot) {
    return false;
  }

  if (rootCert) {
    if (!matchedRoot.certSha256Hex) {
      return false;
    }
    const rootHash = await sha256Hex(rootCert.der);
    if (rootHash.toLowerCase() !== matchedRoot.certSha256Hex.toLowerCase()) {
      return false;
    }
    if (!bytesEqual(rootCert.spkiRaw, matchedRoot.spki)) {
      return false;
    }
  }

  const requireAppleMarkers = opts.requireAppleMarkers ?? true;
  if (requireAppleMarkers) {
    if (!leaf.extensions.oids.includes(LEAF_APPLE_MARKER_OID)) {
      return false;
    }
    if (!intermediate.extensions.oids.includes(INTERMEDIATE_APPLE_MARKER_OID)) {
      return false;
    }
    if (!intermediate.extensions.basicConstraintsCa) {
      return false;
    }
  }
  return true;
}

export type AppleVerifyResult =
  | { ok: true; payload: Record<string, unknown> }
  | { ok: false; status: 400 | 401 | 503; error: string };

export async function verifyAppleJws(
  jws: string,
  env: Env,
  opts: AppleVerifyOptions = {}
): Promise<AppleVerifyResult> {
  const parsed = parseJws(jws);
  if (!parsed) {
    return { ok: false, status: 400, error: INVALID_APPLE_TRANSACTION_MESSAGE };
  }

  const publicKey = env.APPLE_JWS_PUBLIC_KEY?.trim();
  if (publicKey) {
    const valid = await verifyEs256(parsed.signingInput, parsed.signature, publicKey);
    if (!valid) {
      return { ok: false, status: 401, error: INVALID_APPLE_TRANSACTION_MESSAGE };
    }
    return { ok: true, payload: parsed.payload };
  }

  if (parsed.header.x5c !== undefined) {
    const valid = await verifyX5cChain(parsed, opts);
    if (!valid) {
      return { ok: false, status: 401, error: INVALID_APPLE_TRANSACTION_MESSAGE };
    }
    return { ok: true, payload: parsed.payload };
  }

  if (env.APPLE_ALLOW_UNVERIFIED_DEV_JWS === "true") {
    return { ok: true, payload: parsed.payload };
  }

  return { ok: false, status: 401, error: INVALID_APPLE_TRANSACTION_MESSAGE };
}

export function asNumber(value: unknown): number | undefined {
  if (typeof value === "number" && Number.isFinite(value)) {
    return value;
  }
  if (typeof value === "string" && value.trim().length > 0) {
    const parsed = Number(value);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }
  return undefined;
}

export function asString(value: unknown): string | undefined {
  return typeof value === "string" && value.trim().length > 0 ? value.trim() : undefined;
}

export function parseAppleEnvironment(value: unknown): AppleEnvironment | null {
  if (value === "Sandbox" || value === "Production") {
    return value;
  }
  return null;
}

export function extractAppleTransactionClaims(
  payload: Record<string, unknown>
): AppleTransactionClaims | null {
  const originalTransactionId = asString(payload.originalTransactionId);
  const productId = asString(payload.productId);
  const expiresDate = asNumber(payload.expiresDate);
  if (!originalTransactionId || !productId || expiresDate === undefined) {
    return null;
  }
  let environment: AppleEnvironment = "Production";
  if (payload.environment !== undefined) {
    const parsedEnvironment = parseAppleEnvironment(payload.environment);
    if (!parsedEnvironment) {
      return null;
    }
    environment = parsedEnvironment;
  }
  return {
    originalTransactionId,
    productId,
    expiresDate,
    bundleId: asString(payload.bundleId),
    revocationDate: asNumber(payload.revocationDate),
    environment
  };
}

export function isAllowedProductId(productId: string): boolean {
  return (VALID_PRODUCT_IDS as readonly string[]).includes(productId);
}

export function appleExpiryMs(expiresDate: number): number {
  return expiresDate < 1_000_000_000_000 ? expiresDate * 1000 : expiresDate;
}

export type ClaimsValidationResult =
  | { ok: true; expiresAt: number }
  | { ok: false; status: 400 | 401; error: string };

export function validateClaims(
  claims: AppleTransactionClaims,
  env: Env,
  nowMs: number
): ClaimsValidationResult {
  if (!claims.bundleId || claims.bundleId !== expectedBundleId(env)) {
    return { ok: false, status: 400, error: INVALID_APPLE_TRANSACTION_MESSAGE };
  }
  if (!isAllowedProductId(claims.productId)) {
    return { ok: false, status: 400, error: INVALID_APPLE_TRANSACTION_MESSAGE };
  }
  const expiresAt = appleExpiryMs(claims.expiresDate);
  if (claims.revocationDate || expiresAt <= nowMs) {
    return { ok: false, status: 401, error: SUBSCRIPTION_INACTIVE_MESSAGE };
  }
  return { ok: true, expiresAt };
}

export async function issueTrialToken(
  env: Env,
  deviceHash: string,
  expiresAtMs: number,
  nowMs: number
): Promise<string> {
  const secret = env.JWT_SECRET;
  if (!secret) {
    throw new Error("JWT_SECRET is not configured");
  }
  const remainingSeconds = Math.max(1, Math.ceil((expiresAtMs - nowMs) / 1000));
  const nowSeconds = Math.floor(nowMs / 1000);
  return signJwt(
    {
      sub: `trial:${deviceHash}`,
      plan: "trial",
      iat: nowSeconds,
      exp: nowSeconds + remainingSeconds,
      dailyLimit: TRIAL_DAILY_LIMIT,
      monthlyLimit: TRIAL_MONTHLY_LIMIT
    },
    secret
  );
}

export async function issueProToken(
  env: Env,
  originalTransactionId: string,
  nowMs: number
): Promise<{ token: string; expiresAt: number }> {
  const secret = env.JWT_SECRET;
  if (!secret) {
    throw new Error("JWT_SECRET is not configured");
  }
  const nowSeconds = Math.floor(nowMs / 1000);
  const exp = nowSeconds + PRO_JWT_TTL_SECONDS;
  const token = await signJwt(
    {
      sub: originalTransactionId,
      plan: "pro",
      iat: nowSeconds,
      exp,
      dailyLimit: PRO_DAILY_LIMIT,
      monthlyLimit: PRO_MONTHLY_LIMIT
    },
    secret
  );
  return { token, expiresAt: exp * 1000 };
}

export async function hashDeviceId(deviceId: string): Promise<string> {
  return sha256Hex(deviceId.toLowerCase());
}

export function notificationStatus(
  notificationType: string,
  subtype?: string
): SubscriptionStatus | null {
  switch (notificationType) {
    case "SUBSCRIBED":
    case "DID_RENEW":
    case "OFFER_REDEEMED":
      return "active";
    case "DID_FAIL_TO_RENEW":
      return subtype === "GRACE_PERIOD" ? "grace" : "expired";
    case "EXPIRED":
    case "GRACE_PERIOD_EXPIRED":
      return "expired";
    case "REFUND":
    case "REVOKE":
      return "revoked";
    default:
      return null;
  }
}
