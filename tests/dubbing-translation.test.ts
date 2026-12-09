// @vitest-environment jsdom
import { afterEach, expect, it, vi } from 'vitest';

vi.mock('../services/androidBridge', () => ({
  bridgeRpcAvailable: () => false,
  nativeFetchText: vi.fn(),
  prahaRpc: vi.fn(),
}));

import { nativeFetchText } from '../services/androidBridge';
import { translateDubCues, translatePlayerDub } from '../services/dubbing';

afterEach(() => vi.mocked(nativeFetchText).mockReset());

it('decodes the HTML entities Google Translate v2 puts in translatedText', async () => {
  vi.mocked(nativeFetchText).mockResolvedValue({
    ok: true,
    status: 200,
    data: JSON.stringify({ data: { translations: [
      { translatedText: 'It&#39;s &quot;fine&quot; &amp; done' },
      { translatedText: 'Ligne&#32;deux' },
    ] } }),
  });
  const cues = await translateDubCues([
    { start: 1, end: 2, text: 'A' },
    { start: 3, end: 4, text: 'B' },
  ], 'fr', 'key');
  expect(cues.map((cue) => cue.text)).toEqual(['It\'s "fine" & done', 'Ligne deux']);
  expect(nativeFetchText).toHaveBeenCalledTimes(1);
});

it('fails loudly when Google returns a short batch', async () => {
  vi.mocked(nativeFetchText).mockResolvedValue({
    ok: true,
    status: 200,
    data: JSON.stringify({ data: { translations: [] } }),
  });
  await expect(translateDubCues([{ start: 0, end: 1, text: 'A' }], 'fr', 'key'))
    .rejects.toThrow(/incomplete translation/i);
});

it('joins the translator\'s fragment array when no Cloud key is set', async () => {
  vi.mocked(nativeFetchText).mockResolvedValue({
    ok: true,
    status: 200,
    data: JSON.stringify([[[ 'Bonjour ', 'Hello ' ], [ 'monde', 'world' ]]]),
  });
  await expect(translatePlayerDub('Hello world', 'fr', '')).resolves.toBe('Bonjour monde');
  expect(vi.mocked(nativeFetchText).mock.calls[0][0]).toContain('translate_a/single');
});
