import type { TrustedRoot } from "../../src/subscription";
import { sha256Hex } from "../../src/jwt";

type CurveName = "P-256" | "P-384";

const encoder = new TextEncoder();

function concat(...parts: Uint8Array[]): Uint8Array {
  let total = 0;
  for (const part of parts) {
    total += part.length;
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.length;
  }
  return out;
}

function encodeLength(length: number): Uint8Array {
  if (length < 0x80) {
    return Uint8Array.of(length);
  }
  const bytes: number[] = [];
  let remaining = length;
  while (remaining > 0) {
    bytes.unshift(remaining & 0xff);
    remaining = Math.floor(remaining / 256);
  }
  return Uint8Array.of(0x80 | bytes.length, ...bytes);
}

function tlv(tag: number, content: Uint8Array): Uint8Array {
  return concat(Uint8Array.of(tag), encodeLength(content.length), content);
}

function seq(...items: Uint8Array[]): Uint8Array {
  return tlv(0x30, concat(...items));
}

function set(...items: Uint8Array[]): Uint8Array {
  return tlv(0x31, concat(...items));
}

function integer(value: number | Uint8Array): Uint8Array {
  let bytes: Uint8Array;
  if (typeof value === "number") {
    const digits: number[] = [];
    let remaining = value;
    if (remaining === 0) {
      digits.push(0);
    }
    while (remaining > 0) {
      digits.unshift(remaining & 0xff);
      remaining = Math.floor(remaining / 256);
    }
    bytes = Uint8Array.from(digits);
  } else {
    bytes = value;
  }
  if (bytes.length === 0) {
    bytes = Uint8Array.of(0);
  }
  if ((bytes[0] & 0x80) !== 0) {
    bytes = concat(Uint8Array.of(0), bytes);
  }
  return tlv(0x02, bytes);
}

function encodeBase128(value: number): number[] {
  const groups: number[] = [];
  let remaining = value;
  do {
    groups.unshift(remaining & 0x7f);
    remaining = Math.floor(remaining / 128);
  } while (remaining > 0);
  return groups.map((group, index) =>
    index < groups.length - 1 ? group | 0x80 : group
  );
}

function oid(dotted: string): Uint8Array {
  const parts = dotted.split(".").map((part) => Number.parseInt(part, 10));
  const values = [parts[0] * 40 + parts[1], ...parts.slice(2)];
  const bytes: number[] = [];
  for (const value of values) {
    bytes.push(...encodeBase128(value));
  }
  return tlv(0x06, Uint8Array.from(bytes));
}

function bitString(content: Uint8Array): Uint8Array {
  return tlv(0x03, concat(Uint8Array.of(0), content));
}

function octetString(content: Uint8Array): Uint8Array {
  return tlv(0x04, content);
}

function booleanTrue(): Uint8Array {
  return tlv(0x01, Uint8Array.of(0xff));
}

function utf8String(value: string): Uint8Array {
  return tlv(0x0c, encoder.encode(value));
}

function name(cn: string): Uint8Array {
  return seq(set(seq(oid("2.5.4.3"), utf8String(cn))));
}

function pad(value: number, width: number): string {
  return String(value).padStart(width, "0");
}

function encodeTime(date: Date): Uint8Array {
  const year = date.getUTCFullYear();
  const rest = `${pad(date.getUTCMonth() + 1, 2)}${pad(date.getUTCDate(), 2)}${pad(
    date.getUTCHours(),
    2
  )}${pad(date.getUTCMinutes(), 2)}${pad(date.getUTCSeconds(), 2)}Z`;
  if (year >= 1950 && year <= 2049) {
    return tlv(0x17, encoder.encode(`${pad(year % 100, 2)}${rest}`));
  }
  return tlv(0x18, encoder.encode(`${pad(year, 4)}${rest}`));
}

function extension(oidString: string, value: Uint8Array, critical = false): Uint8Array {
  const fields = [oid(oidString)];
  if (critical) {
    fields.push(booleanTrue());
  }
  fields.push(octetString(value));
  return seq(...fields);
}

function basicConstraintsCa(): Uint8Array {
  return extension("2.5.29.19", seq(booleanTrue()), true);
}

function appleMarker(oidString: string): Uint8Array {
  return extension(oidString, Uint8Array.of(0x05, 0x00));
}

function rawSignatureToDer(raw: Uint8Array, coordLen: number): Uint8Array {
  if (raw.length !== coordLen * 2) {
    throw new Error(`unexpected ECDSA signature length ${raw.length}`);
  }
  const r = raw.slice(0, coordLen);
  const s = raw.slice(coordLen, coordLen * 2);
  return seq(integer(r), integer(s));
}

export interface MakeCertInput {
  subjectCN: string;
  issuerCN: string;
  subjectKey: CryptoKeyPair;
  issuerKey: CryptoKey;
  issuerCurve: CurveName;
  notBefore: Date;
  notAfter: Date;
  extensions?: Uint8Array[];
  serial?: number;
}

export async function makeCert(input: MakeCertInput): Promise<Uint8Array> {
  const hash = input.issuerCurve === "P-384" ? "SHA-384" : "SHA-256";
  const sigAlgOid =
    input.issuerCurve === "P-384"
      ? "1.2.840.10045.4.3.3"
      : "1.2.840.10045.4.3.2";
  const sigAlg = seq(oid(sigAlgOid));
  const spki = new Uint8Array(
    (await crypto.subtle.exportKey("spki", input.subjectKey.publicKey)) as ArrayBuffer
  );
  const tbsFields: Uint8Array[] = [
    tlv(0xa0, integer(2)),
    integer(input.serial ?? 1),
    sigAlg,
    name(input.issuerCN),
    seq(encodeTime(input.notBefore), encodeTime(input.notAfter)),
    name(input.subjectCN),
    spki
  ];
  if (input.extensions && input.extensions.length > 0) {
    tbsFields.push(tlv(0xa3, seq(...input.extensions)));
  }
  const tbs = seq(...tbsFields);
  const rawSignature = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash },
      input.issuerKey,
      tbs
    )
  );
  const coordLen = input.issuerCurve === "P-384" ? 48 : 32;
  const signatureDer = rawSignatureToDer(rawSignature, coordLen);
  return seq(tbs, sigAlg, bitString(signatureDer));
}

async function generateKeyPair(curve: CurveName): Promise<CryptoKeyPair> {
  return (await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: curve },
    true,
    ["sign", "verify"]
  )) as CryptoKeyPair;
}

export interface MakeChainOptions {
  rootCurve?: CurveName;
  interCurve?: CurveName;
  leafCurve?: CurveName;
  rootNotBefore?: Date;
  rootNotAfter?: Date;
  interNotBefore?: Date;
  interNotAfter?: Date;
  leafNotBefore?: Date;
  leafNotAfter?: Date;
  includeAppleMarkers?: boolean;
}

export interface TestChain {
  rootCertDer: Uint8Array;
  rootSpki: Uint8Array;
  interDer: Uint8Array;
  leafDer: Uint8Array;
  leafPrivateKey: CryptoKey;
}

const LEAF_MARKER_OID = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_MARKER_OID = "1.2.840.113635.100.6.2.1";

export async function makeChain(options: MakeChainOptions = {}): Promise<TestChain> {
  const now = Date.now();
  const rootCurve = options.rootCurve ?? "P-384";
  const interCurve = options.interCurve ?? "P-384";
  const leafCurve = options.leafCurve ?? "P-256";
  const includeMarkers = options.includeAppleMarkers ?? true;

  const rootNotBefore = options.rootNotBefore ?? new Date(now - 4 * 86400000);
  const rootNotAfter = options.rootNotAfter ?? new Date(now + 4 * 365 * 86400000);
  const interNotBefore = options.interNotBefore ?? new Date(now - 3 * 86400000);
  const interNotAfter = options.interNotAfter ?? new Date(now + 3 * 365 * 86400000);
  const leafNotBefore = options.leafNotBefore ?? new Date(now - 2 * 86400000);
  const leafNotAfter = options.leafNotAfter ?? new Date(now + 365 * 86400000);

  const rootKey = await generateKeyPair(rootCurve);
  const interKey = await generateKeyPair(interCurve);
  const leafKey = await generateKeyPair(leafCurve);

  const rootCN = "HAIly Test Root CA";
  const interCN = "HAIly Test Intermediate CA";
  const leafCN = "HAIly Test Leaf";

  const rootCertDer = await makeCert({
    subjectCN: rootCN,
    issuerCN: rootCN,
    subjectKey: rootKey,
    issuerKey: rootKey.privateKey,
    issuerCurve: rootCurve,
    notBefore: rootNotBefore,
    notAfter: rootNotAfter,
    serial: 1,
    extensions: [basicConstraintsCa()]
  });

  const interExtensions = [basicConstraintsCa()];
  if (includeMarkers) {
    interExtensions.push(appleMarker(INTERMEDIATE_MARKER_OID));
  }
  const interDer = await makeCert({
    subjectCN: interCN,
    issuerCN: rootCN,
    subjectKey: interKey,
    issuerKey: rootKey.privateKey,
    issuerCurve: rootCurve,
    notBefore: interNotBefore,
    notAfter: interNotAfter,
    serial: 2,
    extensions: interExtensions
  });

  const leafExtensions = includeMarkers ? [appleMarker(LEAF_MARKER_OID)] : [];
  const leafDer = await makeCert({
    subjectCN: leafCN,
    issuerCN: interCN,
    subjectKey: leafKey,
    issuerKey: interKey.privateKey,
    issuerCurve: interCurve,
    notBefore: leafNotBefore,
    notAfter: leafNotAfter,
    serial: 3,
    extensions: leafExtensions
  });

  const rootSpki = new Uint8Array(
    (await crypto.subtle.exportKey("spki", rootKey.publicKey)) as ArrayBuffer
  );

  return {
    rootCertDer,
    rootSpki,
    interDer,
    leafDer,
    leafPrivateKey: leafKey.privateKey
  };
}

export async function trustedRootForChain(chain: TestChain): Promise<TrustedRoot> {
  return {
    spki: chain.rootSpki,
    certSha256Hex: await sha256Hex(chain.rootCertDer)
  };
}

export function bytesToBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary);
}

function bytesToBase64Url(bytes: Uint8Array): string {
  return bytesToBase64(bytes)
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/g, "");
}

function stringToBase64Url(value: string): string {
  return bytesToBase64Url(encoder.encode(value));
}

export interface SignJwsOptions {
  includeRoot?: boolean;
  alg?: string;
  x5c?: string[];
}

export async function signAppleJws(
  payload: Record<string, unknown>,
  chain: TestChain,
  options: SignJwsOptions = {}
): Promise<string> {
  const x5c =
    options.x5c ??
    [
      bytesToBase64(chain.leafDer),
      bytesToBase64(chain.interDer),
      ...(options.includeRoot ? [bytesToBase64(chain.rootCertDer)] : [])
    ];
  const header = { alg: options.alg ?? "ES256", x5c };
  const headerPart = stringToBase64Url(JSON.stringify(header));
  const payloadPart = stringToBase64Url(JSON.stringify(payload));
  const signingInput = `${headerPart}.${payloadPart}`;
  const rawSignature = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      chain.leafPrivateKey,
      encoder.encode(signingInput)
    )
  );
  return `${signingInput}.${bytesToBase64Url(rawSignature)}`;
}
