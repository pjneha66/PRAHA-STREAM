import type { StreamSubtitle } from '../types';
import { nativeFetchBytes } from './androidBridge';
import { evictOldest } from './cacheCaps';
import { decodeSubtitleBytes, isolateRtlText } from './subtitleCharset';

function parseTimestampToMs(raw: string): number | null {
  const cleaned = raw.trim().replace(',', '.');
  const match = cleaned.match(/^(?:(\d{1,2}):)?(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$/);
  if (!match) return null;
  const hours = Number(match[1] || 0);
  const minutes = Number(match[2] || 0);
  const seconds = Number(match[3] || 0);
  const millis = Number((match[4] || '0').padEnd(3, '0'));
  return ((hours * 3600) + (minutes * 60) + seconds) * 1000 + millis;
}

function formatVttTimestamp(ms: number): string {
  const clamped = Math.max(0, Math.round(ms));
  const hours = Math.floor(clamped / 3600000);
  const minutes = Math.floor((clamped % 3600000) / 60000);
  const seconds = Math.floor((clamped % 60000) / 1000);
  const millis = clamped % 1000;
  return `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}.${String(millis).padStart(3, '0')}`;
}

/**
 * Shifts WebVTT/SRT cue timestamps by `offsetSeconds` and normalizes any SRT
 * or ASS dialogue text into valid HTML5 `WEBVTT` content.
 */
export function convertToWebVtt(rawContent: string, offsetSeconds = 0): string {
  const offsetMs = Math.round(offsetSeconds * 1000);
  const normalized = rawContent.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').trim();

  // Basic ASS/SSA Dialogue parser
  if (/\[Events\]/i.test(normalized) && /^Dialogue:/m.test(normalized)) {
    const cues: string[] = ['WEBVTT', ''];
    normalized.split('\n').forEach((line) => {
      if (!line.startsWith('Dialogue:')) return;
      const parts = line.slice('Dialogue:'.length).split(',');
      if (parts.length < 10) return;
      const startMs = parseTimestampToMs(parts[1]);
      const endMs = parseTimestampToMs(parts[2]);
      if (startMs === null || endMs === null) return;
      const text = parts.slice(9).join(',').replace(/\{[^}]*\}/g, '').replace(/\\N/gi, '\n').trim();
      if (!text) return;
      cues.push(`${formatVttTimestamp(startMs + offsetMs)} --> ${formatVttTimestamp(endMs + offsetMs)}`);
      cues.push(isolateRtlText(text));
      cues.push('');
    });
    return cues.join('\n');
  }

  const lines = normalized.split('\n');
  const output: string[] = ['WEBVTT', ''];
  const startIndex = /^WEBVTT\b/i.test(lines[0] || '') ? 1 : 0;

  for (let i = startIndex; i < lines.length; i += 1) {
    const line = lines[i];
    // Skip standalone numeric SRT cue indices right above a timing line
    if (/^\d+$/.test(line.trim()) && lines[i + 1]?.includes('-->')) {
      continue;
    }
    if (line.includes('-->')) {
      const [rawStart, rawRest] = line.split('-->');
      const restParts = (rawRest || '').trim().split(/\s+/);
      const rawEnd = restParts[0] || '';
      const cueSettings = restParts.slice(1).join(' ');
      const startMs = parseTimestampToMs(rawStart);
      const endMs = parseTimestampToMs(rawEnd);
      if (startMs !== null && endMs !== null) {
        const header = `${formatVttTimestamp(startMs + offsetMs)} --> ${formatVttTimestamp(endMs + offsetMs)}`;
        output.push(cueSettings ? `${header} ${cueSettings}` : header);
        continue;
      }
    }
    // Cue text only: the header, timing lines, blank separators and SRT
    // indices must stay byte-identical for the track parser.
    const structural = line === '' || /^WEBVTT\b/i.test(line) || /^\d+$/.test(line.trim());
    output.push(structural ? line : isolateRtlText(line));
  }

  return output.join('\n');
}

const rawSubtitleCache = new Map<string, string>();

function rememberRawSubtitle(url: string, raw: string): void {
  rawSubtitleCache.set(url, raw);
  // Subtitle payloads are full text documents; cap the cache so a binge
  // session cannot accumulate hundreds of them (audit M-open).
  evictOldest(rawSubtitleCache, 40);
}

/**
 * Subtitle bytes are decoded here rather than through `Response.text()`, which
 * always assumes UTF-8 and turns a windows-1251 file into replacement squares.
 */
async function fetchSubtitleText(
  url: string,
  headers: Record<string, string> | undefined,
  timeoutMs: number,
  language?: string | null,
): Promise<{ ok: boolean; status: number; text: string }> {
  const res = await nativeFetchBytes(url, { headers, timeoutMs });
  if (!res.ok || !res.bytes) return { ok: false, status: res.status, text: '' };
  return { ok: true, status: res.status, text: decodeSubtitleBytes(res.bytes, language) };
}

/**
 * Prepares a subtitle track so `<video><track>` can always render it:
 * converts `.srt` / `.ass` into `WEBVTT`, bypasses CORS on Android, and
 * applies `offsetSeconds` cue shifting when non-zero.
 */
export async function prepareSubtitleUrl(subtitle: StreamSubtitle, offsetSeconds = 0): Promise<string> {
  if (!subtitle.url) return '';
  const isVttDirect = /\.vtt($|\?)/i.test(subtitle.url) && offsetSeconds === 0 && !subtitle.headers;
  if (isVttDirect && !subtitle.url.startsWith('data:')) {
    // Still try fetching to avoid cross-origin <track> rejection, fallback to raw URL
    try {
      let raw = rawSubtitleCache.get(subtitle.url);
      if (!raw) {
        const res = await fetchSubtitleText(subtitle.url, subtitle.headers, 10000, subtitle.language);
        if (res.ok && res.text) {
          raw = res.text;
          rememberRawSubtitle(subtitle.url, raw);
        }
      }
      if (raw) {
        const vtt = convertToWebVtt(raw, offsetSeconds);
        return URL.createObjectURL(new Blob([vtt], { type: 'text/vtt' }));
      }
    } catch {
      return subtitle.url;
    }
    return subtitle.url;
  }

  let raw = rawSubtitleCache.get(subtitle.url);
  if (!raw) {
    if (subtitle.url.startsWith('blob:')) {
      const resp = await fetch(subtitle.url);
      raw = decodeSubtitleBytes(new Uint8Array(await resp.arrayBuffer()), subtitle.language);
    } else {
      const resp = await fetchSubtitleText(subtitle.url, subtitle.headers, 12000, subtitle.language);
      if (!resp.ok) throw new Error(`Subtitle HTTP ${resp.status}`);
      raw = resp.text;
    }
    rememberRawSubtitle(subtitle.url, raw);
  }

  const vtt = convertToWebVtt(raw, offsetSeconds);
  return URL.createObjectURL(new Blob([vtt], { type: 'text/vtt' }));
}

const LANGUAGE_NAMES: Record<string, string> = {
  en: 'English', eng: 'English',
  hi: 'Hindi', hin: 'Hindi',
  ja: 'Japanese', jpn: 'Japanese',
  es: 'Spanish', spa: 'Spanish',
  fr: 'French', fra: 'French', fre: 'French',
  de: 'German', deu: 'German', ger: 'German',
  it: 'Italian', ita: 'Italian',
  pt: 'Portuguese', por: 'Portuguese',
  ru: 'Russian', rus: 'Russian',
  ko: 'Korean', kor: 'Korean',
  zh: 'Chinese', zho: 'Chinese', chi: 'Chinese',
  ar: 'Arabic', ara: 'Arabic',
  ta: 'Tamil', tam: 'Tamil',
  te: 'Telugu', tel: 'Telugu',
  kn: 'Kannada', kan: 'Kannada',
  ml: 'Malayalam', mal: 'Malayalam',
  bn: 'Bengali', ben: 'Bengali',
  pa: 'Punjabi', pan: 'Punjabi',
  mr: 'Marathi', mar: 'Marathi',
  gu: 'Gujarati', guj: 'Gujarati',
  ur: 'Urdu', urd: 'Urdu',
  fa: 'Persian', fas: 'Persian', per: 'Persian',
  vi: 'Vietnamese', vie: 'Vietnamese',
  th: 'Thai', tha: 'Thai',
  id: 'Indonesian', ind: 'Indonesian',
  ms: 'Malay', msa: 'Malay', may: 'Malay',
  fil: 'Filipino', tgl: 'Tagalog',
  pl: 'Polish', pol: 'Polish',
  tr: 'Turkish', tur: 'Turkish',
  uk: 'Ukrainian', ukr: 'Ukrainian',
  nl: 'Dutch', nld: 'Dutch', dut: 'Dutch',
  sv: 'Swedish', swe: 'Swedish',
  no: 'Norwegian', nor: 'Norwegian',
  da: 'Danish', dan: 'Danish',
  fi: 'Finnish', fin: 'Finnish',
  el: 'Greek', ell: 'Greek', gre: 'Greek',
  cs: 'Czech', ces: 'Czech', cze: 'Czech',
  hu: 'Hungarian', hun: 'Hungarian',
  ro: 'Romanian', ron: 'Romanian', rum: 'Romanian',
  he: 'Hebrew', heb: 'Hebrew',
};

export function resolveLanguageName(code?: string | null): string | null {
  if (!code) return null;
  const clean = code.trim().toLowerCase();
  if (!clean || clean === 'und' || clean === 'unknown') return null;
  if (LANGUAGE_NAMES[clean]) return LANGUAGE_NAMES[clean];
  try {
    if (typeof Intl !== 'undefined' && Intl.DisplayNames) {
      const dn = new Intl.DisplayNames(['en'], { type: 'language' });
      const resolved = dn.of(clean);
      if (resolved && resolved.toLowerCase() !== clean) return resolved;
    }
  } catch {
    // Ignore invalid language tags
  }
  return null;
}

export function formatAudioCodec(codec?: string | null, channels?: number): string {
  if (!codec && !channels) return '';
  const c = (codec || '').trim().toLowerCase();
  let name = '';
  if (c.includes('mp4a') || c.includes('aac')) name = 'AAC';
  else if (c.includes('eac3') || c.includes('ec-3')) name = 'E-AC-3 (Dolby Digital+)';
  else if (c.includes('ac-3') || c.includes('ac3')) name = 'AC-3 (Dolby Digital)';
  else if (c.includes('dts')) name = 'DTS';
  else if (c.includes('truehd') || c.includes('mlp')) name = 'TrueHD';
  else if (c.includes('opus')) name = 'Opus';
  else if (c.includes('flac')) name = 'FLAC';
  else if (c.includes('vorb')) name = 'Vorbis';
  else if (c.includes('mp3')) name = 'MP3';
  else if (c) name = c.toUpperCase();

  let chan = '';
  if (channels === 1) chan = 'Mono';
  else if (channels === 2) chan = 'Stereo';
  else if (channels === 6) chan = '5.1';
  else if (channels === 8) chan = '7.1';

  if (name && chan) return `${name} · ${chan}`;
  return name || chan;
}

export function formatSubtitleCodec(codec?: string | null): string {
  if (!codec) return 'Subtitle';
  const c = codec.trim().toLowerCase();
  if (c.includes('pgs') || c.includes('bd_sub')) return 'PGS';
  if (c.includes('vobsub') || c.includes('dvd') || c === 'spu') return 'VobSub';
  if (c.includes('vtt')) return 'WebVTT';
  if (c.includes('ssa') || c.includes('ass')) return 'ASS/SSA';
  if (c.includes('srt') || c.includes('subrip') || c === 'subt') return 'SRT';
  return codec.toUpperCase();
}

export async function parseLocalSubtitleFile(file: File): Promise<StreamSubtitle> {
  const content = decodeSubtitleBytes(new Uint8Array(await file.arrayBuffer()));
  const vtt = convertToWebVtt(content, 0);
  const blobUrl = URL.createObjectURL(new Blob([vtt], { type: 'text/vtt' }));
  rememberRawSubtitle(blobUrl, content);
  const baseName = file.name.replace(/\.(srt|vtt|ass|ssa)$/i, '');
  return {
    id: `local:${Date.now()}:${file.name}`,
    url: blobUrl,
    language: 'local',
    name: `${baseName} (Local)`,
  };
}
