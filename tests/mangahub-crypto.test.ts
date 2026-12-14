import { describe, expect, it } from 'vitest';
import {
  base64UrlBytes, mangaHubAccess, mangaHubDataSourceKey, mangaHubPageUrls,
  openSealedList, sealedParts,
} from '../services/jsPacker';

const toBase64Url = (bytes: Uint8Array): string =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

/** Seals a payload exactly as MangaHubSite's reader reads one back. */
async function seal(payload: string, key: Uint8Array) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const cryptoKey = await crypto.subtle.importKey('raw', key as BufferSource, 'AES-GCM', false, ['encrypt']);
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: iv as BufferSource, tagLength: 128 }, cryptoKey, new TextEncoder().encode(payload)));
  // The wire carries the tag separately; WebCrypto keeps it on the end.
  const data = sealed.slice(0, sealed.length - 16);
  const tag = sealed.slice(sealed.length - 16);
  return `enc:v1:key7:${toBase64Url(iv)}:${toBase64Url(tag)}:${toBase64Url(data)}`;
}

describe('MangaHubSite’s sealed chapter lists', () => {
  it('reads and writes base64url without its padding', () => {
    expect([...base64UrlBytes('YWJj')]).toEqual([97, 98, 99]);
    // The site strips the padding; the decoder pads it back.
    expect([...base64UrlBytes('YQ')]).toEqual([97]);
    expect([...base64UrlBytes('-_-_')]).toEqual([251, 255, 191]);
  });

  it('reads only a list that is actually sealed', () => {
    expect(sealedParts('enc:v1:a:b:c:d')).toHaveLength(6);
    expect(sealedParts('{"p":"x"}')).toBeNull();
    expect(sealedParts('enc:v2:a:b:c:d')).toBeNull();
  });

  it('opens a sealed list with its key', async () => {
    const key = crypto.getRandomValues(new Uint8Array(32));
    const payload = JSON.stringify({ p: '/m/1/', i: ['001.jpg', '002.jpg'] });
    const sealed = await seal(payload, key);
    const parts = sealedParts(sealed)!;
    expect(await openSealedList(key, parts)).toBe(payload);
  });

  it('turns the opened list into picture URLs', async () => {
    expect(mangaHubPageUrls(JSON.stringify({ p: '/m/1/', i: ['001.jpg', '002.jpg'] })))
      .toEqual(['https://imgx.mghcdn.com/m/1/001.jpg', 'https://imgx.mghcdn.com/m/1/002.jpg']);
    expect(mangaHubPageUrls('not json')).toEqual([]);
  });

  it('reads the access token the page’s cookie carries', () => {
    expect(mangaHubAccess('mhub_access=abc123; Path=/; HttpOnly')).toBe('abc123');
    expect(mangaHubAccess('other=1; mhub_access=xyz; Path=/')).toBe('xyz');
    expect(mangaHubAccess('')).toBeNull();
    expect(mangaHubAccess(undefined)).toBeNull();
  });

  it('finds the site’s own dataSourceKey, www. or not', () => {
    const js = 'x={domain:"mangafox.fun",other:1,dataSourceKey:"abc9z"},y={domain:"b.example",dataSourceKey:"z9"}';
    expect(mangaHubDataSourceKey(js, 'https://mangafox.fun')).toBe('abc9z');
    expect(mangaHubDataSourceKey(js, 'https://www.mangafox.fun')).toBe('abc9z');
    // Another mirror's key is not this site's: it is refused silently, so
    // the unknown host gets nothing rather than a key that answers empty.
    expect(mangaHubDataSourceKey(js, 'https://mangahub.us')).toBeNull();
    expect(mangaHubDataSourceKey('nothing here', 'https://mangafox.fun')).toBeNull();
  });
});
