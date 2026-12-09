// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest';
import { onDetailsRequested } from '../services/cloudstreamService';

/**
 * The native host forwards an extension's "open this title" call as a
 * `details` event on `window.__prahaCloudStreamEvent`. The service exposed
 * `onDetailsRequested`, but nothing subscribed, so those calls were dropped
 * and the extension's own navigation buttons looked dead.
 */
type Emit = (type: string, detail: unknown) => void;
const emit = () => (window as unknown as { __prahaCloudStreamEvent?: Emit }).__prahaCloudStreamEvent;

afterEach(() => vi.restoreAllMocks());

describe('CloudStream details events', () => {
  it('delivers a valid details event to subscribers', () => {
    const handler = vi.fn();
    const off = onDetailsRequested(handler);
    expect(emit()).toBeTypeOf('function');

    emit()?.('details', { apiName: 'ext.a', url: 'https://x/1', name: 'Show' });
    expect(handler).toHaveBeenCalledWith({ apiName: 'ext.a', url: 'https://x/1', name: 'Show' });
    off();
  });

  it('drops malformed events and honours unsubscribe', () => {
    const handler = vi.fn();
    const off = onDetailsRequested(handler);

    emit()?.('details', null);
    emit()?.('details', 'text');
    emit()?.('details', { apiName: '', url: 'https://x/1' });
    emit()?.('details', { apiName: 'ext.a', url: '' });
    expect(handler).not.toHaveBeenCalled();

    off();
    emit()?.('details', { apiName: 'ext.a', url: 'https://x/2', name: 'Later' });
    expect(handler).not.toHaveBeenCalled();
  });
});
