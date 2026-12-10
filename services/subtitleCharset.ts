/**
 * Subtitle files routinely arrive in whatever encoding the uploader's machine
 * had as its default: UTF-8 from one source, windows-1251 from another, UTF-16
 * from a desktop editor. `<track>` only accepts UTF-8, so decoding has to
 * happen here instead of letting `Response.text()` guess (it always assumes
 * UTF-8). Ported from NuvioMobile's SubtitleCharsetDetector.kt.
 */

const CHARSET_BY_LANGUAGE: Record<string, string> = {
  ru: 'windows-1251', uk: 'windows-1251', bg: 'windows-1251', be: 'windows-1251',
  mk: 'windows-1251', sr: 'windows-1251',
  pl: 'windows-1250', cs: 'windows-1250', sk: 'windows-1250', hu: 'windows-1250',
  ro: 'windows-1250', hr: 'windows-1250', sl: 'windows-1250', bs: 'windows-1250',
  sq: 'windows-1250',
  et: 'windows-1257', lv: 'windows-1257', lt: 'windows-1257',
  tr: 'windows-1254',
  he: 'windows-1255', yi: 'windows-1255',
  ar: 'windows-1256', fa: 'windows-1256', ur: 'windows-1256',
  th: 'windows-874',
  vi: 'windows-1258',
  el: 'windows-1253',
  ko: 'euc-kr',
  zh: 'gb18030',
  ja: 'shift_jis',
};

function normalizeLanguage(hint?: string | null): string {
  if (!hint) return '';
  return hint.trim().toLowerCase().split(/[-_]/)[0].slice(0, 3);
}

export function charsetForLanguage(hint?: string | null): string | null {
  const code = normalizeLanguage(hint);
  if (!code) return null;
  if (CHARSET_BY_LANGUAGE[code]) return CHARSET_BY_LANGUAGE[code];
  // Three-letter ISO 639-2 codes are common in stream metadata.
  const threeLetter: Record<string, string> = {
    rus: 'windows-1251', ukr: 'windows-1251', bul: 'windows-1251',
    pol: 'windows-1250', ces: 'windows-1250', cze: 'windows-1250',
    slk: 'windows-1250', hun: 'windows-1250', ron: 'windows-1250', rum: 'windows-1250',
    tur: 'windows-1254',
    heb: 'windows-1255',
    ara: 'windows-1256', per: 'windows-1256', fas: 'windows-1256', urd: 'windows-1256',
    tha: 'windows-874',
    vie: 'windows-1258',
    ell: 'windows-1253', gre: 'windows-1253',
    kor: 'euc-kr',
    zho: 'gb18030', chi: 'gb18030',
    jpn: 'shift_jis',
  };
  return threeLetter[code] ?? null;
}

interface Bom {
  encoding: string;
  length: number;
}

function detectBom(bytes: Uint8Array): Bom | null {
  if (bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf) {
    return { encoding: 'utf-8', length: 3 };
  }
  if (bytes.length >= 2 && bytes[0] === 0xff && bytes[1] === 0xfe) {
    return { encoding: 'utf-16le', length: 2 };
  }
  if (bytes.length >= 2 && bytes[0] === 0xfe && bytes[1] === 0xff) {
    return { encoding: 'utf-16be', length: 2 };
  }
  return null;
}

function decodesAsUtf8(bytes: Uint8Array): boolean {
  try {
    new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    return true;
  } catch {
    return false;
  }
}

function sniffMetaCharset(bytes: Uint8Array): string | null {
  // Only the ASCII prefix is inspected, so a latin1 view is safe even when the
  // rest of the file is UTF-16 or a single-byte codepage.
  const head = new TextDecoder('windows-1252').decode(bytes.subarray(0, 2048));
  const meta = /charset\s*=\s*["']?\s*([a-z0-9._:-]+)/i.exec(head);
  if (meta) return meta[1].toLowerCase();
  const xml = /encoding\s*=\s*["']([a-z0-9._:-]+)["']/i.exec(head);
  return xml ? xml[1].toLowerCase() : null;
}

/** UTF-16 without a BOM is identifiable by the alternating zero bytes. */
function sniffUtf16(bytes: Uint8Array): string | null {
  const sample = bytes.subarray(0, Math.min(bytes.length, 512));
  if (sample.length < 8) return null;
  let oddZeros = 0;
  let evenZeros = 0;
  for (let i = 0; i < sample.length; i += 1) {
    if (sample[i] === 0) {
      if (i % 2 === 0) evenZeros += 1;
      else oddZeros += 1;
    }
  }
  const pairs = sample.length / 2;
  if (oddZeros > pairs * 0.3 && evenZeros < pairs * 0.05) return 'utf-16le';
  if (evenZeros > pairs * 0.3 && oddZeros < pairs * 0.05) return 'utf-16be';
  return null;
}

function decodeWith(bytes: Uint8Array, encoding: string): string {
  const text = new TextDecoder(encoding).decode(bytes);
  return text.replace(/^\uFEFF/, '');
}

/**
 * Decodes subtitle bytes into text. UTF-8 (with or without BOM) wins whenever
 * the bytes are valid UTF-8; otherwise the language hint chooses the codepage
 * the file was almost certainly written in, and windows-1252 is the last
 * resort because every byte maps to exactly one character.
 */
export function decodeSubtitleBytes(bytes: Uint8Array, languageHint?: string | null): string {
  if (!bytes || bytes.length === 0) return '';
  const bom = detectBom(bytes);
  if (bom) return decodeWith(bytes.subarray(bom.length), bom.encoding);
  const utf16 = sniffUtf16(bytes);
  if (utf16) return decodeWith(bytes, utf16);
  if (decodesAsUtf8(bytes)) return decodeWith(bytes, 'utf-8');
  const candidate = charsetForLanguage(languageHint) || sniffMetaCharset(bytes) || 'windows-1252';
  try {
    return decodeWith(bytes, candidate);
  } catch {
    return decodeWith(bytes, 'windows-1252');
  }
}

const RTL_CHAR = /[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]/;

/**
 * Wraps a line in a first-strong-isolate run so the bidi algorithm keeps a
 * RTL cue's leading punctuation on the right side of the sentence. Without it,
 * "…השלום" renders its ellipsis at the wrong end. Ported from NuvioMobile's
 * PlayerSubtitleRtlFix.kt.
 */
export function isolateRtlText(text: string): string {
  if (!text || text.includes('\u2068') || !RTL_CHAR.test(text)) return text;
  return `\u2068${text}\u2069`;
}
