// @vitest-environment jsdom
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { nativeFetchText, nativeFetchBytes, configureAppDns, getCachedProxyPort, hasNativeHeaderProxy } from '../services/androidBridge';

// The bridge module attaches its reply listener to the first bridge object it
// sees, so every test shares one object and swaps only the responder.
const bridgeListeners: Array<(event: { data: unknown }) => void> = [];
let bridgeResponder: ((message: { method: string }) => unknown) | null = null;

function installBridge(resultFor: (message: { method: string }) => unknown): void {
  bridgeResponder = resultFor;
  if ((window as any).prahaNativeBridge) return;
  (window as any).prahaNativeBridge = {
    postMessage: (raw: string) => {
      const message = JSON.parse(raw) as { id: string; method: string };
      const result = bridgeResponder?.(message);
      for (const listener of bridgeListeners) {
        listener({ data: JSON.stringify({ id: message.id, ok: true, result }) });
      }
    },
    addEventListener: (_type: string, listener: (event: { data: unknown }) => void) => {
      bridgeListeners.push(listener);
    },
  };
}

describe('AndroidBridge nativeFetchText', () => {
  const originalPrahaNative = (window as any).PrahaNative;
  const originalCallback = (window as any).__prahaNativeHttpCallback;

  beforeEach(() => {
    delete (window as any).PrahaNative;
    delete (window as any).__prahaNativeHttpCallback;
  });

  afterEach(() => {
    (window as any).PrahaNative = originalPrahaNative;
    (window as any).__prahaNativeHttpCallback = originalCallback;
  });

  it('uses async bridge httpRequestAsync when available and delivers response via callback', async () => {
    let capturedReqId = '';
    let capturedUrl = '';
    let capturedMethod = '';

    (window as any).PrahaNative = {
      isAndroid: () => true,
      httpRequestAsync: vi.fn((reqId: string, url: string, method: string) => {
        capturedReqId = reqId;
        capturedUrl = url;
        capturedMethod = method;

        // Simulate native thread callback
        setTimeout(() => {
          if ((window as any).__prahaNativeHttpCallback) {
            (window as any).__prahaNativeHttpCallback(
              reqId,
              JSON.stringify({ ok: true, status: 200, body: '{"success":true}' }),
            );
          }
        }, 10);
      }),
    };

    const result = await nativeFetchText('https://example.com/api', {
      headers: { 'User-Agent': 'Custom-UA' },
      timeoutMs: 5000,
    });

    expect(capturedUrl).toBe('https://example.com/api');
    expect(capturedMethod).toBe('GET');
    expect(result.ok).toBe(true);
    expect(result.status).toBe(200);
    expect(result.data).toBe('{"success":true}');
  });

  it('falls back to synchronous httpRequest when httpRequestAsync is not available', async () => {
    (window as any).PrahaNative = {
      isAndroid: () => true,
      httpRequest: vi.fn(() => JSON.stringify({ ok: true, status: 200, body: 'sync-data' })),
    };

    const result = await nativeFetchText('https://example.com/api', {
      headers: { 'User-Agent': 'Custom-UA' },
    });

    expect(result.ok).toBe(true);
    expect(result.status).toBe(200);
    expect(result.data).toBe('sync-data');
  });

  it('caches native proxy port', () => {
    (window as any).PrahaNative = {
      isAndroid: () => true,
      getProxyPort: vi.fn().mockReturnValueOnce(9999).mockReturnValueOnce(8888),
    };

    expect(getCachedProxyPort()).toBe(9999);
    // Cached check
    expect(getCachedProxyPort()).toBe(9999);
    expect(hasNativeHeaderProxy()).toBe(true);
  });

  it('decodes base64 reply from the bridge for binary fetches', async () => {
    installBridge(() => JSON.stringify({ ok: true, status: 200, body: 'AAFiYw==', encoding: 'base64' }));

    const result = await nativeFetchBytes('https://example.com/catalog.gz');

    expect(result.ok).toBe(true);
    expect(result.status).toBe(200);
    expect(Array.from(result.bytes ?? [])).toEqual([0, 1, 98, 99]);
  });

  it('does not fall back to CORS-restricted browser fetch when encrypted DNS is active', async () => {
    installBridge((message) => (message.method === 'httpRequest'
      ? JSON.stringify({ ok: false, status: 0, error: 'Encrypted DNS could not resolve' })
      : true));

    expect(await configureAppDns('cloudflare', true)).toBe(true);
    const fetchSpy = vi.fn();
    vi.stubGlobal('fetch', fetchSpy);
    try {
      const result = await nativeFetchBytes('https://example.com/catalog.gz');
      expect(result.ok).toBe(false);
      expect(fetchSpy).not.toHaveBeenCalled();
    } finally {
      vi.unstubAllGlobals();
      // Leave the module-level flag as the rest of the suite expects it.
      await configureAppDns('system', true);
    }
  });
});
