// @vitest-environment node
import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../services/pluginTransport', () => ({ pluginFetch: vi.fn() }));

import { pluginFetch } from '../services/pluginTransport';
import { refreshPluginRepository } from '../services/pluginRepositories';
import type { PluginRepository } from '../types';

const URL = 'https://raw.example/owner/repo.json';

const answer = (plugins: Array<{ id: string; url: string }>) => ({
  status: 200,
  url: URL,
  headers: {},
  text: JSON.stringify({ name: 'Repo', plugins }),
});

const stored = (browse?: string[]): PluginRepository => ({
  url: URL,
  name: 'Old name',
  kind: 'repo',
  enabled: false,
  installedAt: 123,
  updatedAt: 456,
  ...(browse ? { browse } : {}),
  plugins: [
    { id: 'a', name: 'A', url: 'https://raw.example/a.js', version: '', note: '', types: ['movie', 'tv'], scraper: false, vega: false, enabled: true },
    { id: 'b', name: 'B', url: 'https://raw.example/b.js', version: '', note: '', types: ['movie', 'tv'], scraper: false, vega: false, enabled: false },
  ],
});

beforeEach(() => {
  vi.mocked(pluginFetch).mockReset();
});

describe('refreshPluginRepository', () => {
  it('keeps the user\'s catalogs choice, minus plugins the repo dropped', async () => {
    vi.mocked(pluginFetch).mockResolvedValue(answer([{ id: 'a', url: 'a.js' }, { id: 'b', url: 'b.js' }]));
    const refreshed = await refreshPluginRepository(stored(['a', 'gone']));
    expect(refreshed.browse).toEqual(['a']);
  });

  it('leaves "not picked yet" alone when no catalogs were chosen', async () => {
    vi.mocked(pluginFetch).mockResolvedValue(answer([{ id: 'a', url: 'a.js' }]));
    const refreshed = await refreshPluginRepository(stored());
    expect(refreshed.browse).toBeUndefined();
  });

  it('keeps per-plugin switches and the repository\'s own on/off state', async () => {
    vi.mocked(pluginFetch).mockResolvedValue(answer([{ id: 'a', url: 'a.js' }, { id: 'b', url: 'b.js' }, { id: 'new', url: 'new.js' }]));
    const refreshed = await refreshPluginRepository(stored(['a']));
    const byId = new Map(refreshed.plugins.map((plugin) => [plugin.id, plugin.enabled]));
    expect(byId.get('a')).toBe(true);
    expect(byId.get('b')).toBe(false);
    expect(byId.get('new')).toBe(true);
    expect(refreshed.enabled).toBe(false);
    expect(refreshed.installedAt).toBe(123);
  });
});
