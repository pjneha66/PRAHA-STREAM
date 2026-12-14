import CryptoJS from 'crypto-js';
import { nativeFetchBytes, proxyStreamUrlWithHeaders } from './androidBridge';
import { pbAll, pbMessage, pbNumber, pbOne, pbRead, pbString, type PbField } from './protobuf';
import type { MangaChapterLink } from './mangaEngines';

/**
 * MANGA Plus by Shueisha, ported from VyseTV's `mangaplus.dart`.
 *
 * Two APIs answer the same protobuf, with no schema:
 *
 *   * the **website's** `title_list` for titles (the website lists only part of
 *     a running series, so chapters come from the other one);
 *   * the **app's** API for a title's chapters and a chapter's pictures. It
 *     wants an anonymous device's secret — registered once, kept, and minted
 *     again if the API stops knowing it — and shuts out a client that asks about
 *     ten times in a few seconds, so calls go **one at a time, 700 ms apart**.
 *
 * Only `nativeFetchBytes` can carry this: protobuf needs the bytes, and the
 * picture token arrives in a `set-cookie` header. It is the one fetch in the app
 * that gives both.
 */

const WEB_API = 'https://jumpg-webapi.tokyo-cdn.com/api';
const APP_API = 'https://jumpg-api.tokyo-cdn.com/api';
const USER_AGENT = 'okhttp/4.12.0';
/** The app asks this often, and no faster: the API answers 10522 when pushed. */
const CALL_GAP_MS = 700;

export interface MangaPlusTitle {
  id: number;
  title: string;
  author: string;
  cover?: string;
  order: number;
}

const decoder = new TextDecoder();
const text = (field: PbField | undefined) => (field?.b ? decoder.decode(field.b) : '');

/** The session token the website's API refuses to answer without. */
function newSession(): string {
  const hex = (count: number) => Array.from({ length: count }, () =>
    Math.floor(Math.random() * 16).toString(16)).join('');
  return `${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}`;
}

/**
 * The whole title list, from the website's API: one group per shelf, and each
 * shelf's titles under field 2. `order` is the popularity rank the reference
 * sorts on.
 */
export function parseMangaPlusTitles(bytes: Uint8Array): MangaPlusTitle[] {
  const view = pbMessage(pbOne(pbMessage(pbOne(pbRead(bytes), 1)), 25));
  const out: MangaPlusTitle[] = [];
  const seen = new Set<number>();
  for (const group of pbAll(view, 1)) {
    for (const entry of pbAll(pbMessage(group), 2)) {
      const fields = pbMessage(entry);
      const id = pbNumber(fields, 1);
      const title = pbString(fields, 2).trim();
      if (!id || !title || seen.has(id)) continue;
      seen.add(id);
      out.push({
        id,
        title,
        author: pbString(fields, 3).trim(),
        cover: pbString(fields, 4).trim() || undefined,
        order: pbNumber(fields, 6),
      });
    }
  }
  return out;
}

/**
 * A title's chapters.
 *
 * A chapter's number is written into its name — `#001`, `#001-1`, `ex` — and a
 * name that carries none keeps rising from the one before, so the list stays
 * ordered. Field 16 at or above 2 marks a paid chapter, which this reader
 * cannot open and must not offer.
 */
export function parseMangaPlusChapters(view: PbField[], base: string): MangaChapterLink[] {
  const flat = pbAll(view, 38).map((entry) => pbMessage(entry));
  const rows = flat.length ? flat : pbAll(view, 28).flatMap((group) =>
    [2, 3, 4].flatMap((number) => pbAll(pbMessage(group), number).map((entry) => pbMessage(entry))));

  const chapters: MangaChapterLink[] = [];
  const seen = new Set<number>();
  let last: number | null = null;
  for (const fields of rows) {
    const id = pbNumber(fields, 2);
    if (!id || seen.has(id)) continue;
    if (pbNumber(fields, 16) >= 2) continue;
    seen.add(id);
    const name = pbString(fields, 3).trim();
    const match = name.match(/#?(\d+)(?:-(\d+))?/);
    let number = match ? Number(match[1]) + (match[2] ? Number(match[2]) / 100 : 0) : null;
    if (number === null || (last !== null && number <= last)) number = (last ?? 0) + 0.1;
    last = number;
    chapters.push({
      url: `${base}/viewer/${id}`,
      title: match ? `Chapter ${Number.isInteger(number) ? number : Math.round(number * 100) / 100}` : name,
      number: Math.round(number * 100) / 100,
    });
  }
  return chapters;
}

/** A chapter's pictures: field 10's sub-messages, each holding one URL. */
export function parseMangaPlusPages(view: PbField[]): string[] {
  const pages: string[] = [];
  for (const entry of pbAll(view, 1)) {
    const url = text(pbOne(pbMessage(entry), 1));
    if (url && !pages.includes(url)) pages.push(url);
  }
  return pages;
}

// ── the session: one call at a time, 700 ms apart ───────────────────────────

let lastAt = 0;
let queue: Promise<unknown> = Promise.resolve();
let secret: string | null = null;

const SECRET_KEY = 'praha.mangaplus.secret.v1';

function readSecret(): string | null {
  if (secret) return secret;
  try {
    secret = localStorage.getItem(SECRET_KEY);
  } catch {
    secret = null;
  }
  return secret;
}

function writeSecret(value: string | null): void {
  secret = value;
  try {
    if (value) localStorage.setItem(SECRET_KEY, value);
    else localStorage.removeItem(SECRET_KEY);
  } catch {
    // Quota: the device registers once per session instead of once.
  }
}

interface Answer {
  fields: PbField[];
  token: string;
  status: number;
}

class MangaPlusWait extends Error {}
class MangaPlusSubscription extends Error {}
class MangaPlusStaleSecret extends Error {}

/** The error a failed call carries: its text holds the API's own code. */
function errorText(fields: PbField[]): string {
  return [...pbAll(fields, 2), ...pbAll(fields, 5)]
    .map((field) => {
      const message = pbMessage(field);
      return `${pbString(message, 1)} ${pbString(message, 2)}`.trim();
    })
    .join(' ')
    .trim();
}

async function request(
  method: 'GET' | 'PUT',
  base: string,
  path: string,
  params: Record<string, string>,
  extra: Record<string, string> = {},
): Promise<Answer> {
  // Serialised: the previous call settles before the next departs, and the gap
  // between the two is the API's own budget rather than a guess.
  const job = queue.then(async () => {
    const wait = CALL_GAP_MS - (Date.now() - lastAt);
    if (wait > 0) await new Promise((resolve) => setTimeout(resolve, wait));
    lastAt = Date.now();
    const query = new URLSearchParams({ os: 'android', os_ver: '36', app_ver: '250', ...params });
    const withSecret = base === APP_API && readSecret() ? { secret: readSecret() as string } : {};
    for (const [key, value] of Object.entries(withSecret)) query.set(key, value);
    const answer = await nativeFetchBytes(`${base}/${path}?${query.toString()}`, {
      headers: { 'User-Agent': USER_AGENT, Accept: '*/*', ...extra },
      timeoutMs: 20000,
      method,
    });
    const fields = answer.bytes ? pbRead(answer.bytes) : [];
    const cookie = answer.headers?.['set-cookie'] ?? answer.headers?.['Set-Cookie'] ?? '';
    const token = cookie.match(/plus_vw_token=([^;,\s]+)/)?.[1] ?? '';
    return { fields, token, status: answer.status };
  });
  queue = job.then(() => undefined, () => undefined);
  const answer = await job;
  const error = pbOne(answer.fields, 2);
  if (error || answer.status !== 200) {
    const message = error ? errorText(pbMessage(error)) : '';
    if (message.includes('10522')) throw new MangaPlusWait('MANGA Plus asks to wait a few minutes.');
    if (message.includes('11301') || message.includes('11302')) {
      throw new MangaPlusSubscription('This chapter needs a MANGA Plus subscription.');
    }
    if (message.includes('11012') || message.includes('10521')) throw new MangaPlusStaleSecret('stale secret');
    throw new Error(message || `MANGA Plus answered ${answer.status}.`);
  }
  return answer;
}

/** Registers this device once, and keeps the secret the API hands back. */
async function ensureSecret(): Promise<void> {
  if (readSecret()) return;
  const device = CryptoJS.MD5(
    Array.from({ length: 8 }, () => Math.floor(Math.random() * 256).toString(16).padStart(2, '0')).join(''),
  ).toString();
  const answer = await request('PUT', APP_API, 'register', {
    device_token: device,
    // The key is this device's token with the app's own suffix.
    security_key: CryptoJS.MD5(`${device}4Kin9vGg`).toString(),
  });
  const value = pbString(pbMessage(pbOne(answer.fields, 2)), 1);
  if (!value) throw new Error("MANGA Plus didn't register this device.");
  writeSecret(value);
}

/** An app call, with one re-registration when the API no longer knows the device. */
async function appCall(path: string, params: Record<string, string>): Promise<Answer> {
  await ensureSecret();
  try {
    return await request('GET', APP_API, path, params);
  } catch (error) {
    if (!(error instanceof MangaPlusStaleSecret)) throw error;
    writeSecret(null);
    await ensureSecret();
    return request('GET', APP_API, path, params);
  }
}

let titlesCache: { at: number; titles: MangaPlusTitle[] } | null = null;

/** Every title, kept for half an hour: the list is large and barely moves. */
export async function mangaPlusTitles(): Promise<MangaPlusTitle[]> {
  if (titlesCache && Date.now() - titlesCache.at < 30 * 60 * 1000) return titlesCache.titles;
  const answer = await request('GET', WEB_API, 'title_list/allV2', {}, {
    Origin: 'https://mangaplus.shueisha.co.jp',
    Referer: 'https://mangaplus.shueisha.co.jp/',
    'SESSION-TOKEN': newSession(),
  });
  const titles = parseMangaPlusTitles(
    answer.fields.length ? encodeFields(answer.fields) : new Uint8Array(),
  );
  if (titles.length) titlesCache = { at: Date.now(), titles };
  return titles;
}

/**
 * The fields back to bytes, for the parser's own shape: `parseMangaPlusTitles`
 * walks field 1 → 25 → groups, so it is handed the message's bytes rather than
 * its fields. Re-encoding here keeps one parser for both a fetch and a fixture.
 */
function encodeFields(fields: PbField[]): Uint8Array {
  const parts: number[] = [];
  const varint = (value: number) => {
    let rest = value >>> 0;
    while (rest >= 0x80) {
      parts.push((rest & 0x7f) | 0x80);
      rest >>>= 7;
    }
    parts.push(rest);
  };
  for (const field of fields) {
    if (field.b) {
      varint((field.n << 3) | 2);
      varint(field.b.length);
      parts.push(...field.b);
    } else {
      varint((field.n << 3) | 0);
      varint(field.v);
    }
  }
  return new Uint8Array(parts);
}

export async function mangaPlusChapters(titleId: string, base: string): Promise<MangaChapterLink[]> {
  const answer = await appCall('title_detailV3', { title_id: titleId });
  const view = pbMessage(pbOne(pbMessage(pbOne(answer.fields, 8)), 1));
  return parseMangaPlusChapters(view, base);
}

/**
 * A chapter's pictures, each proxied through the app's own header proxy.
 *
 * The picture URLs are signed for a token the answer sets, and an `<img>` can
 * send no headers: the proxy is what carries it. Without the proxy (the web
 * build) the pictures answer 403, which is why this reader is Android-only.
 */
export async function mangaPlusPages(chapterId: string): Promise<string[]> {
  const answer = await appCall('manga_viewer_v3', {
    chapter_id: chapterId,
    split: 'no',
    img_quality: 'super_high',
    ticket_reading: 'no',
    free_reading: 'no',
    subscription_reading: 'yes',
    viewer_mode: 'vertical',
  });
  const urls = parseMangaPlusPages(pbMessage(pbOne(answer.fields, 10)));
  if (!answer.token) return urls;
  return urls.map((url) => proxyStreamUrlWithHeaders(url, {
    'User-Agent': USER_AGENT,
    'Plus-Vw-Token': answer.token,
    Cookie: `plus_vw_token=${answer.token}`,
  }));
}
