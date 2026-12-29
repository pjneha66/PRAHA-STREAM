// The plugin runtime inside the sandbox: the React build runs each ecosystem
// extension in a Web Worker; here the same composed script runs in the
// sandbox's own realm, reached through the guarded fetch beside this file.
import { pluginFetch } from './pluginTransport';

const g: any = globalThis;

/** Captured before an extension can replace the global (AnymeX does). */
const realStorage: any = g.localStorage;

/** Where an extension's preferences live: `<storeKey>` → `{key: value}`. */
const PREFS_STORE_KEY = 'praha.ecosystems.prefs.v1';

function readPrefsStore(): Record<string, Record<string, string>> {
  try {
    const raw = realStorage ? realStorage.getItem(PREFS_STORE_KEY) : null;
    const parsed = raw ? JSON.parse(raw) : {};
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
  } catch (_) {
    return {};
  }
}

export function readEcosystemPrefs(storeKey: string): Record<string, string> {
  return { ...(readPrefsStore()[storeKey] ?? {}) };
}

export function writeEcosystemPref(storeKey: string, key: string, value: string): void {
  ecoPrefOp('set', storeKey, key, value);
}

function ecoPrefOp(op: string, storeKey: string, key: string, value?: string): string | null {
  const store = readPrefsStore();
  const bucket = store[storeKey] ?? (store[storeKey] = {});
  if (op === 'set') {
    if (value == null || value === '') delete bucket[key];
    else bucket[key] = value;
    try {
      if (realStorage) realStorage.setItem(PREFS_STORE_KEY, JSON.stringify(store));
    } catch (_) {
      // Storage full: the preference just does not survive a reload.
    }
    return null;
  }
  return bucket[key] ?? null;
}

/** Globals the ecosystem preludes define, cleared before and after each run. */
const ECO_GLOBALS = [
  '__soraSettings', 'getSetting', 'fetchv2', '__soraDispatch',
  '__skyPrefStore', '__skyCheerio', 'manifest', '__skyEntry', '__skyProbe',
  '__zcDispatch', '__anymexStore', '__ecoRelayPage', '__anymexCall', '__anymexInit',
  '__anymexEnsureExt', '__anymexExt', '__anymexFetchStats', '__anymexResetStats',
  '__ecoExtract', '__ecoExtractor', 'Document', 'Client', 'SharedPreferences', 'Mp4Upload',
  'parseHtmlSync', 'parseHtml', 'parse_html', 'JSDOM', 'getAndUnpack', 'solveCaptcha',
  'loadExtractor', 'getPreference', 'setPreference', 'deobfuscateJsPassword',
  'evaluateJavascriptViaWebview', 'parseDates',
  'sibnetExtractor', 'myTvExtractor', 'okruExtractor', 'voeExtractor', 'vidBomExtractor',
  'streamlareExtractor', 'sendVidExtractor', 'yourUploadExtractor', 'gogoCdnExtractor',
  'doodExtractor', 'streamTapeExtractor', 'mp4UploadExtractor', 'streamWishExtractor',
  'filemoonExtractor', 'Mp4UploadExtractor', 'MP4UploadExtractor', 'StreamWishExtractor',
  'FilemoonExtractor', 'DoodExtractor', 'StreamTapeExtractor', 'VoeExtractor', 'OkruExtractor',
  'quarkVideosExtractor', 'ucVideosExtractor', 'quarkFilesExtractor', 'ucFilesExtractor',
  'searchQueries', 'titleList', 'parseTitle', 'titleScore', 'rankMatches', 'bestMatch',
  'searchBest', 'searchByImdb', 'imdbMatches',
];

function clearEcoGlobals(): void {
  for (const name of ECO_GLOBALS) {
    try {
      delete g[name];
    } catch (_) {
      // Not configurable: skip.
    }
  }
}

async function ecoHttp(url: string, options: any = {}): Promise<any> {
  return pluginFetch(String(url ?? ''), options);
}

function ecoRequire(name: string): any {
  if (name === 'cheerio' || name === 'cheerio-without-node-native' || name === 'react-native-cheerio') return g.cheerio;
  if (name === 'crypto-js') return g.CryptoJS;
  if (name === 'axios') return g.axios;
  if (typeof g.__require === 'function') return g.__require(name);
  throw new Error(`Cannot find module '${name}'`);
}

function safeString(value: unknown): string {
  try {
    return typeof value === 'object' ? JSON.stringify(value) : String(value);
  } catch (_) {
    return '[unprintable]';
  }
}

/**
 * Calls one named function of an ecosystem extension and answers the same
 * `{"ok", data|error}` envelope the worker runtime answers.
 */
export async function runEcosystemCall(
  extension: { name: string },
  code: string,
  fnName: string,
  args: unknown[],
  options: { timeoutMs?: number; envelope?: boolean } = {},
): Promise<{ ok: boolean; data?: unknown; log: string[]; error?: string }> {
  void extension;
  const logs: string[] = [];
  const capture = (...parts: unknown[]) => {
    if (logs.length >= 300) return;
    logs.push(parts.map((part) => (typeof part === 'string' ? part : safeString(part))).join(' ').slice(0, 2000));
  };
  const previous = {
    http: g.http,
    fetch: g.fetch,
    XMLHttpRequest: g.XMLHttpRequest,
    WebSocket: g.WebSocket,
    console: g.console,
    localStorage: g.localStorage,
  };
  clearEcoGlobals();
  g.http = ecoHttp;
  g.fetch = undefined;
  g.XMLHttpRequest = undefined;
  g.WebSocket = undefined;
  g.console = { log: capture, info: capture, warn: capture, error: capture, debug: capture };
  if (!g.crypto) g.crypto = {};
  g.__ecoPrefGet = (storeKey: string, key: string) =>
    Promise.resolve(ecoPrefOp('get', String(storeKey ?? ''), String(key ?? '')));
  g.__ecoPrefSet = (storeKey: string, key: string, value: string) => {
    ecoPrefOp('set', String(storeKey ?? ''), String(key ?? ''), value == null ? '' : String(value));
    return Promise.resolve();
  };
  try {
    const moduleObj = { exports: {} as Record<string, unknown> };
    const factory = new Function(
      'module', 'exports', 'require',
      `${code}\n;return { exported: module.exports, local: function (name) { var fn = globalThis[name]; return typeof fn === 'function' ? fn : undefined; } };`,
    );
    const context = factory(moduleObj, moduleObj.exports, ecoRequire);
    const exported = (context && context.exported) || {};
    const fn = (typeof exported[fnName] === 'function' ? exported[fnName] : undefined)
      || (context && context.local ? context.local(fnName) : undefined);
    if (typeof fn !== 'function') throw new Error(`This extension has no ${fnName}().`);
    const callArgs = Array.isArray(args) ? args : [args];
    const value = await (fn as (...callArgs: unknown[]) => unknown)(...callArgs);
    let data: unknown = value === undefined ? null : value;
    try {
      data = JSON.parse(JSON.stringify(data));
    } catch (_) {
      // A value that cannot be serialised travels as it is.
    }
    if (options && options.envelope && data && typeof data === 'object'
      && typeof (data as Record<string, unknown>).ok === 'boolean') {
      const envelope = data as Record<string, unknown>;
      if (envelope.ok === true) return { ok: true, data: envelope.data === undefined ? null : envelope.data, log: logs };
      return { ok: false, data: null, log: logs, error: String(envelope.error ?? 'The extension failed.') };
    }
    return { ok: true, data, log: logs };
  } catch (error: any) {
    return { ok: false, data: null, log: logs, error: String((error && error.message) || error) };
  } finally {
    g.http = previous.http;
    g.fetch = previous.fetch;
    g.XMLHttpRequest = previous.XMLHttpRequest;
    g.WebSocket = previous.WebSocket;
    g.console = previous.console;
    g.localStorage = previous.localStorage;
    clearEcoGlobals();
  }
}
