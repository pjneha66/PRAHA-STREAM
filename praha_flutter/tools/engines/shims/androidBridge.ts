// Shims for the parts of services/androidBridge.ts the bundled engines use.
// Requests go through the sandbox's own `http()` door to Dart.
const g: any = globalThis;

export interface NativeHttpResult {
  ok: boolean;
  status: number;
  data: string;
  headers: Record<string, string>;
}

export async function nativeFetchText(url: string, options: any = {}): Promise<NativeHttpResult> {
  const res = await g.http(String(url ?? ''), {
    method: options.method || 'GET',
    headers: options.headers || {},
    body: options.body == null ? null : typeof options.body === 'string' ? options.body : JSON.stringify(options.body),
    timeout: options.timeoutMs,
  });
  const status = Number(res && res.status) || 0;
  // The native bridge throws on a transport failure; callers show that as an
  // offline error rather than an empty answer.
  if (!status && res && res.error) throw new Error(String(res.error));
  return {
    ok: status >= 200 && status < 300,
    status,
    data: String(res && res.text != null ? res.text : ''),
    headers: (res && res.headers) || {},
  };
}

export async function nativeFetchBytes(url: string, options: any = {}): Promise<any> {
  const res = await nativeFetchText(url, options);
  const bytes = (g.__utf8Bytes || ((s: string) => [] as any))(res.data);
  return { ok: res.ok, status: res.status, bytes };
}

export function isAndroidApp(): boolean {
  return true;
}

export function isAndroidTv(): boolean {
  return false;
}

export function getNativeAppVersion(): string | null {
  return null;
}

export function safeRemoteUrl(raw: string, options: { allowHttp?: boolean; allowedHosts?: string[] } = {}): string | null {
  if (typeof raw !== 'string' || !raw.trim()) return null;
  let target: any;
  try {
    target = new (g.URL)(raw.trim());
  } catch {
    return null;
  }
  const allowed = options.allowHttp === false ? ['https:'] : ['https:', 'http:'];
  if (!allowed.includes(target.protocol)) return null;
  if (target.username || target.password) return null;
  if (!target.hostname) return null;
  const allow = options.allowedHosts;
  if (allow && allow.length) {
    const host = String(target.hostname).toLowerCase();
    const matches = allow.some((entry) => {
      const rule = entry.toLowerCase();
      return rule.startsWith('*.') ? host.endsWith(rule.slice(1)) : host === rule;
    });
    if (!matches) return null;
  }
  return target.toString();
}

export function getCachedProxyPort(): number {
  return 0;
}

export function hasNativeHeaderProxy(): boolean {
  return false;
}

export function proxyStreamUrlWithHeaders(url: string): string {
  return url;
}

export function resolvePlayableStreamUrl(stream: any): string {
  return String(stream && stream.url ? stream.url : '');
}

export function extractStreamHeaders(stream: any): Record<string, string> {
  const headers: Record<string, string> = {};
  if (stream && stream.headers && typeof stream.headers === 'object') Object.assign(headers, stream.headers);
  const referer = stream && (stream.referer || (stream.behaviorHints && stream.behaviorHints.proxyHeaders));
  if (referer && typeof referer === 'string' && !headers.Referer && !headers.referer) headers.Referer = referer;
  return headers;
}

export function buildImageCandidates(url?: string): string[] {
  return url ? [url] : [];
}

export function buildFallbackImageUrl(url: string): string | null {
  return url || null;
}

export async function openPublicationUrl(_url: string): Promise<boolean> {
  return false;
}

export async function openReaderFile(_url: string): Promise<boolean> {
  return false;
}

export async function openArchiveLoan(_url: string): Promise<boolean> {
  return false;
}

export async function openProtectedEmbed(_url: string): Promise<boolean> {
  return false;
}

export function prahaRpc<T = unknown>(): Promise<T> {
  return Promise.reject(new Error('Not available in this runtime.'));
}

export function setImmersiveFullscreen(): Promise<void> {
  return Promise.resolve();
}

export function enterNativeAndroidPip(): Promise<boolean> {
  return Promise.resolve(false);
}
