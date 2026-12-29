// The guarded fetch a bundled engine uses: one request through the sandbox's
// own http() door, with the same public-address guard the app applies per hop.
import { assertPublicHttpUrl } from '../../../../services/pluginNetwork';

const g: any = globalThis;

export interface PluginHttpResult {
  status: number;
  url: string;
  headers: Record<string, string>;
  text: string;
  error?: string;
}

export async function pluginFetch(url: string, options: any = {}): Promise<PluginHttpResult> {
  let safe: string;
  try {
    safe = assertPublicHttpUrl(String(url ?? '')).toString();
  } catch (error: any) {
    return { status: 0, url: String(url ?? ''), headers: {}, text: '', error: String((error && error.message) || error) };
  }
  try {
    const res = await g.http(safe, {
      method: (options && options.method) || 'GET',
      headers: (options && options.headers) || {},
      body: options && options.body != null ? options.body : null,
      timeout: options && options.timeout ? options.timeout : 20000,
    });
    const status = Number(res && res.status) || 0;
    let text = String(res && res.text != null ? res.text : '');
    // A binary answer arrives base64-encoded; a latin-1 string keeps one char
    // per byte so TextEncoder().encode() round-trips the archive intact.
    if (res && typeof res.base64 === 'string' && res.base64) {
      try {
        text = g.atob(res.base64);
      } catch (_) {
        // Keep the decoded text.
      }
    }
    return {
      status,
      url: (res && res.url) || safe,
      headers: (res && res.headers) || {},
      text,
      error: res && res.error ? String(res.error) : undefined,
    };
  } catch (error: any) {
    return { status: 0, url: safe, headers: {}, text: '', error: String((error && error.message) || error) };
  }
}

export function pluginCanFetch(url: string): boolean {
  try {
    assertPublicHttpUrl(String(url));
    return true;
  } catch {
    return false;
  }
}
