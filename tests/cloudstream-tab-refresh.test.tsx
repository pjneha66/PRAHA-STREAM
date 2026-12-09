// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';

/**
 * Browse freshness and search ordering on the CloudStream tab.
 *
 * 1. Installing an extension changed the device but not Browse: the automatic
 *    home load is keyed on the provider filter, so a new extension's catalogs
 *    stayed invisible until a manual Refresh. The install path now refreshes.
 * 2. Enter submits the search form even while the button is disabled, so two
 *    searches can overlap; without a guard the slower first answer overwrote
 *    the newer results.
 */
type HomeRow = { apiName: string; section: string; name: string; horizontal: boolean; enabled: boolean; items: Array<{ name: string; url: string; apiName: string }> };

const state = vi.hoisted(() => ({
  homeCalls: 0,
  homeRows: [] as HomeRow[],
  catalogCalls: [] as Array<[string, string, boolean]>,
  installHandler: null as null | ((event: { ok: boolean; message?: string }) => void),
  searchResolvers: [] as Array<(value: Array<{ apiName: string; error: null; items: Array<{ name: string; url: string; apiName: string }> }>) => void>,
}));

const plugin = {
  internalName: 'ext.a', name: 'Ext A', version: 1, isOnline: true, loaded: true,
  providerCount: 1, extractorCount: 0,
};

vi.mock('../services/cloudstreamService', () => ({
  cloudStreamAvailable: () => true,
  getHome: async () => {
    state.homeCalls += 1;
    return state.homeRows.map((row) => ({ ...row, items: [...row.items] }));
  },
  getInstalledPlugins: async () => [plugin],
  getProviders: async () => [],
  getRepositories: async () => [],
  getRepositoryPlugins: async () => [],
  addRepository: async () => undefined,
  removeRepository: async () => undefined,
  installPlugin: async () => undefined,
  installMissing: async () => undefined,
  uninstallPlugin: async () => undefined,
  updatePlugins: async () => undefined,
  pickPluginFile: async () => undefined,
  setCatalogEnabled: async (apiName: string, section: string, enabled: boolean) => {
    state.catalogCalls.push([apiName, section, enabled]);
    state.homeRows = state.homeRows.map((row) => (row.section === section ? { ...row, enabled } : row));
  },
  onInstallFinished: (handler: (event: { ok: boolean; message?: string }) => void) => {
    state.installHandler = handler;
    return () => undefined;
  },
  search: (query: string) => new Promise((resolve) => {
    state.searchResolvers.push(resolve);
  }),
}));

import CloudStreamView from '../components/CloudStreamView';

beforeEach(() => {
  state.homeCalls = 0;
  state.homeRows = [{ apiName: 'ext.a', section: 'movies', name: 'Movies', horizontal: true, enabled: true, items: [] }];
  state.catalogCalls = [];
  state.installHandler = null;
  state.searchResolvers = [];
});

afterEach(() => cleanup());

describe('CloudStream tab', () => {
  it('reloads the home rows after a file install finishes', async () => {
    render(<CloudStreamView onOpenItem={vi.fn()} notify={vi.fn()} />);

    await waitFor(() => expect(state.homeCalls).toBe(1));
    expect(state.installHandler).not.toBeNull();

    await act(async () => { state.installHandler?.({ ok: true }); });

    await waitFor(() => expect(state.homeCalls).toBe(2));
  });

  it('keeps a hidden catalog on screen so it can be shown again', async () => {
    state.homeRows = [{ apiName: 'ext.a', section: 'movies', name: 'Movies', horizontal: true, enabled: false, items: [] }];
    render(<CloudStreamView onOpenItem={vi.fn()} notify={vi.fn()} />);

    await waitFor(() => expect(screen.queryAllByText('Hidden').length).toBeGreaterThan(0));
    fireEvent.click(screen.getByLabelText('Show the Movies row'));

    await waitFor(() => expect(state.catalogCalls).toEqual([['ext.a', 'movies', true]]));
    await waitFor(() => expect(screen.queryAllByText('Shown').length).toBeGreaterThan(0));
    expect(screen.queryByText('Hidden')).toBeNull();
  });

  it('keeps the newest search result when an older one answers later', async () => {
    render(<CloudStreamView onOpenItem={vi.fn()} notify={vi.fn()} />);
    await waitFor(() => expect(state.homeCalls).toBe(1));

    const input = screen.getByLabelText('Search CloudStream providers') as HTMLInputElement;
    fireEvent.change(input, { target: { value: 'term' } });
    const form = input.closest('form') as HTMLFormElement;
    fireEvent.submit(form);
    fireEvent.submit(form);
    await waitFor(() => expect(state.searchResolvers.length).toBe(2));

    const batch = (name: string) => [{ apiName: 'ext.a', error: null, items: [{ name, url: `https://x/${name}`, apiName: 'ext.a' }] }];
    await act(async () => { state.searchResolvers[1](batch('newer')); });
    await waitFor(() => expect(screen.queryAllByText('newer').length).toBeGreaterThan(0));

    await act(async () => { state.searchResolvers[0](batch('older')); });
    expect(screen.queryByText('older')).toBeNull();
    expect(screen.queryAllByText('newer').length).toBeGreaterThan(0);
  });
});
