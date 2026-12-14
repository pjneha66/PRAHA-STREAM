/**
 * The Dean Edwards packer, decoded.
 *
 * Two of the roster's families ship their reader as packed JavaScript and
 * expect the reader to unpack it: FoxHere's `chapterfun.ashx` answers a packed
 * script whose `pvalue` array is the picture names, and several of the film
 * scrapers do the same. Ported from VyseTV's `unpackJs`
 * (`lib/data/sources/film_sources/extra_scrapers.dart`), which is the same
 * decoder every other reader uses.
 */

const PACKED = /\}\('((?:\\'|[^'])*)',\s*(\d+),\s*(\d+),\s*'((?:\\'|[^'])*)'\.split\('\|'\)/;

/** The payload's radix-`radix` word key, as the packer's own `e()` writes it. */
function wordKey(index: number, radix: number): string {
  const digit = index % radix;
  const rest = index < radix ? '' : wordKey(Math.floor(index / radix), radix);
  // Above 35 the packer leaves base36 and uses a shifted code point.
  return rest + (digit > 35 ? String.fromCharCode(digit + 29) : digit.toString(36));
}

/**
 * The script a packed body wraps, or `null` when the body is not packed.
 *
 * The packer's dictionary maps keys to words, and a key with no word keeps
 * itself — which is how a payload can share the packer's syntax without every
 * identifier being a substitution.
 */
export function unpackJs(body: string): string | null {
  const match = (body || '').match(PACKED);
  if (!match) return null;
  const payload = match[1];
  const radix = Number(match[2]);
  let count = Number(match[3]);
  const words = match[4].split('|');
  if (!Number.isFinite(radix) || radix < 2 || !Number.isFinite(count)) return null;

  const dictionary = new Map<string, string>();
  while (count > 0) {
    count -= 1;
    const key = wordKey(count, radix);
    dictionary.set(key, count < words.length && words[count] ? words[count] : key);
  }

  return payload
    .replace(/\\'/g, "'")
    // Word boundaries, so a key inside a longer identifier is left alone.
    .replace(/\b\w+\b/g, (word) => dictionary.get(word) ?? word);
}

// ── MangaHub's sealed chapter lists ─────────────────────────────────────────

/**
 * MangaHubSite seals a chapter's page list (`enc:v1:<keyId>:<iv>:<tag>:<data>`)
 * and hands the key out separately, so the list on the wire is not the list.
 * The two helpers below are the whole of what that needs: a base64url decode
 * that tolerates the padding the site leaves out, and the AES-GCM open.
 */

/** base64url, padded back to a length the decoder accepts. */
export function base64UrlBytes(value: string): Uint8Array {
  const padded = value.padEnd(Math.ceil(value.length / 4) * 4, '=');
  const binary = atob(padded.replace(/-/g, '+').replace(/_/g, '/'));
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}

/** The five parts of a sealed list, or `null` when it is not sealed. */
export function sealedParts(value: string): string[] | null {
  const parts = (value || '').split(':');
  if (parts.length !== 6 || parts[0] !== 'enc' || parts[1] !== 'v1') return null;
  return parts;
}

/**
 * Opens a sealed list with its key. AES-GCM's tag travels with the ciphertext
 * in WebCrypto but is a field of its own on the wire, so it is appended back
 * before the call — and `tagLength: 128` is what makes WebCrypto treat the
 * last 16 bytes as that tag rather than as data.
 */
export async function openSealedList(key: Uint8Array, parts: string[]): Promise<string> {
  const iv = base64UrlBytes(parts[3]);
  const tag = base64UrlBytes(parts[4]);
  const data = base64UrlBytes(parts[5]);
  const sealed = new Uint8Array(data.length + tag.length);
  sealed.set(data, 0);
  sealed.set(tag, data.length);
  const cryptoKey = await crypto.subtle.importKey('raw', key as BufferSource, 'AES-GCM', false, ['decrypt']);
  const clear = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: iv as BufferSource, tagLength: 128 },
    cryptoKey,
    sealed as BufferSource,
  );
  return new TextDecoder().decode(clear);
}

/** `{p: "prefix", i: ["1.jpg"]}` → the picture URLs, in order. */
export function mangaHubPageUrls(payload: string): string[] {
  let parsed: unknown;
  try {
    parsed = JSON.parse(payload);
  } catch {
    return [];
  }
  const list = parsed as { p?: unknown; i?: unknown };
  const prefix = String(list?.p ?? '').replace(/^\//, '');
  if (!Array.isArray(list?.i)) return [];
  return (list.i as unknown[])
    .map((entry) => String(entry))
    .filter(Boolean)
    .map((entry) => `https://imgx.mghcdn.com/${prefix}${entry}`);
}

/** `mhub_access=…` out of a `set-cookie` header, or `null`. */
export function mangaHubAccess(cookies: string | undefined): string | null {
  const match = (cookies || '').match(/mhub_access=([^;,\s]+)/);
  return match ? match[1] : null;
}

/**
 * The site's GraphQL `dataSourceKey`, which lives in its compiled client
 * bundle next to the host it belongs to: `domain:"<host>",…dataSourceKey:"…"`.
 * The `www.` prefix is what a bundle never carries.
 */
export function mangaHubDataSourceKey(js: string, base: string): string | null {
  let host = '';
  try {
    host = new URL(base).hostname;
  } catch {
    return null;
  }
  const bare = host.replace(/^www\./, '');
  // Matched on this host only: a bundle names every mirror, and another
  // site's key is a key this site's API refuses — silently, as an empty
  // chapter list rather than an error.
  const match = (js || '').match(
    new RegExp(`domain:"${bare.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}",[^}]*dataSourceKey:"([a-z0-9]+)"`),
  );
  return match ? match[1] : null;
}
