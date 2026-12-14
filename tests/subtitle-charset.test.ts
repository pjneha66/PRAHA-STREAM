import { describe, it, expect } from 'vitest';
import {
  charsetForLanguage,
  decodeSubtitleBytes,
  isolateRtlText,
} from '../services/subtitleCharset';
import { convertToWebVtt } from '../services/subtitleService';

const utf8 = (text: string): Uint8Array => new TextEncoder().encode(text);

const utf16leWithBom = (text: string): Uint8Array => {
  const out = new Uint8Array(2 + text.length * 2);
  out[0] = 0xff;
  out[1] = 0xfe;
  for (let i = 0; i < text.length; i += 1) {
    const code = text.charCodeAt(i);
    out[2 + i * 2] = code & 0xff;
    out[3 + i * 2] = code >> 8;
  }
  return out;
};

describe('subtitle byte decoding', () => {
  it('handles an empty payload', () => {
    expect(decodeSubtitleBytes(new Uint8Array())).toBe('');
  });

  it('strips a UTF-8 BOM and decodes UTF-8 text', () => {
    const bytes = new Uint8Array([0xef, 0xbb, 0xbf, ...utf8('Привет')]);
    expect(decodeSubtitleBytes(bytes)).toBe('Привет');
  });

  it('decodes UTF-16 with a BOM', () => {
    expect(decodeSubtitleBytes(utf16leWithBom('Привет'))).toBe('Привет');
  });

  it('uses the language hint for a legacy codepage', () => {
    // "Привет" in windows-1251 — invalid UTF-8, unreadable as latin-1.
    const cp1251 = new Uint8Array([0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2]);
    expect(decodeSubtitleBytes(cp1251, 'ru')).toBe('Привет');
    expect(decodeSubtitleBytes(cp1251, 'rus')).toBe('Привет');
  });

  it('maps Polish subtitles to windows-1250', () => {
    const cp1250 = new Uint8Array([0xa3, 0xf3, 0x64, 0x9f]);
    expect(decodeSubtitleBytes(cp1250, 'pl')).toBe('Łódź');
  });

  it('reads the charset from an XML/HTML declaration when there is no hint', () => {
    const prefix = utf8('<?xml version="1.0" encoding="windows-1251"?>\n');
    const body = new Uint8Array([0xcf, 0xf0, 0xe8, 0xe2, 0xe5, 0xf2]);
    const bytes = new Uint8Array(prefix.length + body.length);
    bytes.set(prefix);
    bytes.set(body, prefix.length);
    expect(decodeSubtitleBytes(bytes)).toBe('<?xml version="1.0" encoding="windows-1251"?>\nПривет');
  });

  it('falls back to windows-1252 for unlabelled single-byte text', () => {
    const latin = new Uint8Array([0x43, 0x61, 0x66, 0xe9]);
    expect(decodeSubtitleBytes(latin)).toBe('Café');
  });

  it('knows the common subtitle languages', () => {
    expect(charsetForLanguage('ja')).toBe('shift_jis');
    expect(charsetForLanguage('zh-CN')).toBe('gb18030');
    expect(charsetForLanguage('ko')).toBe('euc-kr');
    expect(charsetForLanguage('ar')).toBe('windows-1256');
    expect(charsetForLanguage('th')).toBe('windows-874');
    expect(charsetForLanguage('en')).toBeNull();
    expect(charsetForLanguage()).toBeNull();
  });
});

describe('RTL isolation', () => {
  it('wraps Hebrew and Arabic cue lines in isolates', () => {
    expect(isolateRtlText('שלום עולם')).toBe('\u2068שלום עולם\u2069');
    expect(isolateRtlText('...مرحبا')).toBe('\u2068...مرحبا\u2069');
  });

  it('leaves LTR text and already-isolated text alone', () => {
    expect(isolateRtlText('Hello world')).toBe('Hello world');
    expect(isolateRtlText('\u2068שלום\u2069')).toBe('\u2068שלום\u2069');
    expect(isolateRtlText('')).toBe('');
  });
});

describe('WebVTT conversion with RTL cues', () => {
  it('isolates cue text without touching timestamps or indices', () => {
    const srt = '1\n00:00:01,000 --> 00:00:03,500\nשלום עולם\n';
    const vtt = convertToWebVtt(srt);
    expect(vtt).toContain('00:00:01.000 --> 00:00:03.500');
    expect(vtt).toContain('\u2068שלום עולם\u2069');
    expect(vtt).not.toContain('\u20681\u2069');
  });

  it('keeps the offset shift when the cue is RTL', () => {
    const srt = '00:00:01,000 --> 00:00:02,000\nمرحبا\n';
    const vtt = convertToWebVtt(srt, 1.5);
    expect(vtt).toContain('00:00:02.500 --> 00:00:03.500');
    expect(vtt).toContain('\u2068مرحبا\u2069');
  });
});
