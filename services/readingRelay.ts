import { nativeFetchText } from './androidBridge';
import { comicsRelayUrl } from './comicsRelay';

const isVerificationPage = (html: string) =>
  /<title>[^<]*(?:just a moment|ddos.guard|verify you are human|human verification|checking your browser)/i.test(html)
  // WeLib answers a redirect at `/verify_captcha`, whose page names itself
  // "Verify you are human by completing the action below".
  || /\/verify_captcha/.test(html);

export class ReadingVerificationRequired extends Error {
  constructor() {
    super('Complete the site’s browser verification to continue.');
  }
}

export async function fetchReadingPage(source: string, url: string, headers?: Record<string, string>): Promise<string> {
  const request = (target: string, requestHeaders?: Record<string, string>) =>
    nativeFetchText(target, { timeoutMs: 6500, headers: requestHeaders });
  const direct = await request(url, headers).catch(() => null);
  const needsVerification = Boolean(direct?.data && isVerificationPage(direct.data));
  // Anna's Archive, its WeLib mirror and Z-Library all answer a browser check
  // to a plain fetch: the reader is told to pass it rather than shown nothing.
  if (needsVerification && (source === 'annasarchive' || source === 'welib' || source === 'zlib')) {
    throw new ReadingVerificationRequired();
  }
  if (direct?.ok && direct.data && !needsVerification) return direct.data;

  if (import.meta.env.MODE !== 'test') {
    try {
      const response = await request(comicsRelayUrl(`/reading-page/${source}?${new URLSearchParams({ url })}`, true));
      if (response.ok && response.data && !isVerificationPage(response.data)) return response.data;
    } catch { /* Surface one source error to the reader. */ }
  }
  throw new Error('Could not load this source.');
}
