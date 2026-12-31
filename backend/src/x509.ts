export interface Tlv {
  tag: number;
  len: number;
  headerLen: number;
  start: number;
  end: number;
}

export type EcCurveName = "P-256" | "P-384";
export type EcHashName = "SHA-256" | "SHA-384";

export interface X509Extensions {
  oids: string[];
  basicConstraintsCa: boolean;
}

export interface ParsedSpki {
  spkiRaw: Uint8Array;
  curve: EcCurveName;
  coordLen: number;
}

export interface X509Cert {
  der: Uint8Array;
  tbsRaw: Uint8Array;
  issuerRaw: Uint8Array;
  subjectRaw: Uint8Array;
  validityNotBefore: number;
  validityNotAfter: number;
  spkiRaw: Uint8Array;
  curve: EcCurveName;
  coordLen: number;
  sigAlgOid: string;
  sigHash: EcHashName;
  signatureDer: Uint8Array;
  extensions: X509Extensions;
}

const OID_EC_PUBLIC_KEY = "1.2.840.10045.2.1";
const OID_P256 = "1.2.840.10045.3.1.7";
const OID_P384 = "1.3.132.0.34";
const OID_ECDSA_WITH_SHA256 = "1.2.840.10045.4.3.2";
const OID_ECDSA_WITH_SHA384 = "1.2.840.10045.4.3.3";
const OID_BASIC_CONSTRAINTS = "2.5.29.19";

export function readTlv(bytes: Uint8Array, offset: number): Tlv | null {
  if (offset < 0 || offset >= bytes.length) {
    return null;
  }
  const tag = bytes[offset];
  if ((tag & 0x1f) === 0x1f) {
    return null;
  }
  let cursor = offset + 1;
  if (cursor >= bytes.length) {
    return null;
  }
  const firstLen = bytes[cursor];
  cursor += 1;
  let len: number;
  if (firstLen < 0x80) {
    len = firstLen;
  } else {
    const lengthBytes = firstLen & 0x7f;
    if (lengthBytes === 0 || lengthBytes > 4) {
      return null;
    }
    if (cursor + lengthBytes > bytes.length) {
      return null;
    }
    len = 0;
    for (let index = 0; index < lengthBytes; index += 1) {
      len = len * 256 + bytes[cursor + index];
    }
    cursor += lengthBytes;
  }
  const start = cursor;
  const end = start + len;
  if (end > bytes.length) {
    return null;
  }
  return { tag, len, headerLen: start - offset, start, end };
}

function rawTlv(bytes: Uint8Array, tlv: Tlv): Uint8Array {
  return bytes.slice(tlv.start - tlv.headerLen, tlv.end);
}

function readChildren(bytes: Uint8Array, container: Tlv): Tlv[] | null {
  const children: Tlv[] = [];
  let offset = container.start;
  while (offset < container.end) {
    const child = readTlv(bytes, offset);
    if (!child || child.end > container.end) {
      return null;
    }
    children.push(child);
    offset = child.end;
  }
  if (offset !== container.end) {
    return null;
  }
  return children;
}

export function oidToString(bytes: Uint8Array): string | null {
  if (bytes.length === 0) {
    return null;
  }
  const values: number[] = [];
  let value = 0;
  let pending = false;
  for (const byte of bytes) {
    value = value * 128 + (byte & 0x7f);
    pending = true;
    if ((byte & 0x80) === 0) {
      values.push(value);
      value = 0;
      pending = false;
    }
  }
  if (pending || values.length === 0) {
    return null;
  }
  const combined = values[0];
  let arc1: number;
  let arc2: number;
  if (combined < 40) {
    arc1 = 0;
    arc2 = combined;
  } else if (combined < 80) {
    arc1 = 1;
    arc2 = combined - 40;
  } else {
    arc1 = 2;
    arc2 = combined - 80;
  }
  return [arc1, arc2, ...values.slice(1)].join(".");
}

function parseOidTlv(bytes: Uint8Array, tlv: Tlv): string | null {
  if (tlv.tag !== 0x06) {
    return null;
  }
  return oidToString(bytes.subarray(tlv.start, tlv.end));
}

function parseHashOid(oid: string): EcHashName | null {
  if (oid === OID_ECDSA_WITH_SHA256) {
    return "SHA-256";
  }
  if (oid === OID_ECDSA_WITH_SHA384) {
    return "SHA-384";
  }
  return null;
}

function curveFromOid(oid: string): { curve: EcCurveName; coordLen: number } | null {
  if (oid === OID_P256) {
    return { curve: "P-256", coordLen: 32 };
  }
  if (oid === OID_P384) {
    return { curve: "P-384", coordLen: 48 };
  }
  return null;
}

export function parseSpki(spki: Uint8Array): ParsedSpki | null {
  const seq = readTlv(spki, 0);
  if (!seq || seq.tag !== 0x30 || seq.end !== spki.length) {
    return null;
  }
  const children = readChildren(spki, seq);
  if (!children || children.length < 2) {
    return null;
  }
  const alg = children[0];
  const bitString = children[1];
  if (alg.tag !== 0x30 || bitString.tag !== 0x03) {
    return null;
  }
  const algChildren = readChildren(spki, alg);
  if (!algChildren || algChildren.length < 2) {
    return null;
  }
  const algOid = parseOidTlv(spki, algChildren[0]);
  const curveOid = parseOidTlv(spki, algChildren[1]);
  if (algOid !== OID_EC_PUBLIC_KEY || !curveOid) {
    return null;
  }
  const curveInfo = curveFromOid(curveOid);
  if (!curveInfo) {
    return null;
  }
  return {
    spkiRaw: spki.slice(),
    curve: curveInfo.curve,
    coordLen: curveInfo.coordLen
  };
}

function parseTime(bytes: Uint8Array, tlv: Tlv): number | null {
  if (tlv.tag !== 0x17 && tlv.tag !== 0x18) {
    return null;
  }
  let text: string;
  try {
    text = new TextDecoder().decode(bytes.subarray(tlv.start, tlv.end));
  } catch {
    return null;
  }
  let year: number;
  let match: RegExpExecArray | null;
  if (tlv.tag === 0x17) {
    match = /^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text);
    if (!match) {
      return null;
    }
    const twoDigitYear = Number.parseInt(match[1], 10);
    year = twoDigitYear < 50 ? 2000 + twoDigitYear : 1900 + twoDigitYear;
  } else {
    match = /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/.exec(text);
    if (!match) {
      return null;
    }
    year = Number.parseInt(match[1], 10);
  }
  const month = Number.parseInt(match[2], 10);
  const day = Number.parseInt(match[3], 10);
  const hour = Number.parseInt(match[4], 10);
  const minute = Number.parseInt(match[5], 10);
  const second = Number.parseInt(match[6], 10);
  if (
    month < 1 ||
    month > 12 ||
    day < 1 ||
    day > 31 ||
    hour > 23 ||
    minute > 59 ||
    second > 59
  ) {
    return null;
  }
  const ms = Date.UTC(year, month - 1, day, hour, minute, second);
  if (!Number.isFinite(ms)) {
    return null;
  }
  return ms;
}

function parseValidity(
  bytes: Uint8Array,
  tlv: Tlv
): { notBefore: number; notAfter: number } | null {
  if (tlv.tag !== 0x30) {
    return null;
  }
  const children = readChildren(bytes, tlv);
  if (!children || children.length < 2) {
    return null;
  }
  const notBefore = parseTime(bytes, children[0]);
  const notAfter = parseTime(bytes, children[1]);
  if (notBefore === null || notAfter === null) {
    return null;
  }
  return { notBefore, notAfter };
}

function parseExtensions(bytes: Uint8Array, tlv: Tlv): X509Extensions | null {
  const oids: string[] = [];
  let basicConstraintsCa = false;
  if (tlv.tag !== 0xa3) {
    return null;
  }
  const explicitChildren = readChildren(bytes, tlv);
  if (!explicitChildren || explicitChildren.length !== 1) {
    return null;
  }
  const extensionsSeq = explicitChildren[0];
  if (extensionsSeq.tag !== 0x30) {
    return null;
  }
  const extensionTlvs = readChildren(bytes, extensionsSeq);
  if (!extensionTlvs) {
    return null;
  }
  for (const extensionTlv of extensionTlvs) {
    if (extensionTlv.tag !== 0x30) {
      return null;
    }
    const fields = readChildren(bytes, extensionTlv);
    if (!fields || fields.length < 2) {
      return null;
    }
    const extOid = parseOidTlv(bytes, fields[0]);
    if (!extOid) {
      return null;
    }
    oids.push(extOid);
    let valueTlv: Tlv | null = null;
    for (const field of fields.slice(1)) {
      if (field.tag === 0x04) {
        valueTlv = field;
        break;
      }
    }
    if (!valueTlv) {
      return null;
    }
    if (extOid === OID_BASIC_CONSTRAINTS) {
      const valueBytes = bytes.subarray(valueTlv.start, valueTlv.end);
      const bcSeq = readTlv(valueBytes, 0);
      if (!bcSeq || bcSeq.tag !== 0x30 || bcSeq.end !== valueBytes.length) {
        return null;
      }
      const bcChildren = readChildren(valueBytes, bcSeq);
      if (!bcChildren) {
        return null;
      }
      if (bcChildren.length > 0 && bcChildren[0].tag === 0x01) {
        const boolLen = bcChildren[0].end - bcChildren[0].start;
        if (boolLen !== 1) {
          return null;
        }
        basicConstraintsCa = valueBytes[bcChildren[0].start] !== 0;
      }
    }
  }
  return { oids, basicConstraintsCa };
}

export function parseCertificate(der: Uint8Array): X509Cert | null {
  const outer = readTlv(der, 0);
  if (!outer || outer.tag !== 0x30 || outer.end !== der.length) {
    return null;
  }
  const outerChildren = readChildren(der, outer);
  if (!outerChildren || outerChildren.length !== 3) {
    return null;
  }
  const [tbsTlv, sigAlgTlv, sigValueTlv] = outerChildren;
  if (tbsTlv.tag !== 0x30 || sigAlgTlv.tag !== 0x30 || sigValueTlv.tag !== 0x03) {
    return null;
  }
  const sigAlgChildren = readChildren(der, sigAlgTlv);
  if (!sigAlgChildren || sigAlgChildren.length < 1) {
    return null;
  }
  const sigAlgOid = parseOidTlv(der, sigAlgChildren[0]);
  if (!sigAlgOid) {
    return null;
  }
  const sigHash = parseHashOid(sigAlgOid);
  if (!sigHash) {
    return null;
  }
  if (sigValueTlv.end - sigValueTlv.start < 1) {
    return null;
  }
  if (der[sigValueTlv.start] !== 0) {
    return null;
  }
  const signatureDer = der.slice(sigValueTlv.start + 1, sigValueTlv.end);

  const tbsChildren = readChildren(der, tbsTlv);
  if (!tbsChildren || tbsChildren.length < 6) {
    return null;
  }
  let index = 0;
  if (tbsChildren[0].tag === 0xa0) {
    index = 1;
  }
  if (tbsChildren.length < index + 6) {
    return null;
  }
  const serial = tbsChildren[index];
  const tbsSigAlg = tbsChildren[index + 1];
  const issuer = tbsChildren[index + 2];
  const validity = tbsChildren[index + 3];
  const subject = tbsChildren[index + 4];
  const spkiTlv = tbsChildren[index + 5];
  if (
    serial.tag !== 0x02 ||
    tbsSigAlg.tag !== 0x30 ||
    issuer.tag !== 0x30 ||
    validity.tag !== 0x30 ||
    subject.tag !== 0x30 ||
    spkiTlv.tag !== 0x30
  ) {
    return null;
  }
  const parsedValidity = parseValidity(der, validity);
  if (!parsedValidity) {
    return null;
  }
  const spkiRaw = rawTlv(der, spkiTlv);
  const parsedSpki = parseSpki(spkiRaw);
  if (!parsedSpki) {
    return null;
  }
  let extensions: X509Extensions = { oids: [], basicConstraintsCa: false };
  for (const extra of tbsChildren.slice(index + 6)) {
    if (extra.tag === 0xa3) {
      const parsed = parseExtensions(der, extra);
      if (!parsed) {
        return null;
      }
      extensions = parsed;
    }
  }
  return {
    der: der.slice(),
    tbsRaw: rawTlv(der, tbsTlv),
    issuerRaw: rawTlv(der, issuer),
    subjectRaw: rawTlv(der, subject),
    validityNotBefore: parsedValidity.notBefore,
    validityNotAfter: parsedValidity.notAfter,
    spkiRaw,
    curve: parsedSpki.curve,
    coordLen: parsedSpki.coordLen,
    sigAlgOid,
    sigHash,
    signatureDer,
    extensions
  };
}

function normalizeInteger(bytes: Uint8Array, coordLen: number): Uint8Array | null {
  if (bytes.length === 0) {
    return null;
  }
  if ((bytes[0] & 0x80) !== 0) {
    return null;
  }
  let start = 0;
  while (start < bytes.length - 1 && bytes[start] === 0) {
    start += 1;
  }
  const trimmed = bytes.subarray(start);
  if (trimmed.length > coordLen) {
    return null;
  }
  return trimmed;
}

export function ecdsaDerToRaw(der: Uint8Array, coordLen: number): Uint8Array | null {
  if (coordLen <= 0) {
    return null;
  }
  const seq = readTlv(der, 0);
  if (!seq || seq.tag !== 0x30 || seq.end !== der.length) {
    return null;
  }
  const children = readChildren(der, seq);
  if (!children || children.length !== 2) {
    return null;
  }
  const rTlv = children[0];
  const sTlv = children[1];
  if (rTlv.tag !== 0x02 || sTlv.tag !== 0x02) {
    return null;
  }
  const r = normalizeInteger(der.subarray(rTlv.start, rTlv.end), coordLen);
  const s = normalizeInteger(der.subarray(sTlv.start, sTlv.end), coordLen);
  if (!r || !s) {
    return null;
  }
  const out = new Uint8Array(coordLen * 2);
  out.set(r, coordLen - r.length);
  out.set(s, coordLen * 2 - s.length);
  return out;
}
