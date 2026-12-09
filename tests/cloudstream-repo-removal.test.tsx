// @vitest-environment jsdom
import React from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';

/**
 * Removing a repository uninstalls its extensions, so the tab asks first and the
 * toast says so; a repository with nothing installed removes in one tap.
 */
const state = vi.hoisted(() => ({
  removed: [] as string[],
  repoPlugins: [] as Array<{ internalName: string; name: string; version: number; installed: boolean; updateAvailable: boolean; status: number; tvTypes: string[]; description: null; language: null; iconUrl: null; fileSize: null; repositoryUrl: string }>,
}));

const repo = { name: 'Test Repo', url: 'https://example.com/repo.json', iconUrl: null, description: null };

function availablePlugin(installed: boolean) {
  return {
    internalName: 'ext.a', name: 'Ext A', version: 1, installed, updateAvailable: false,
    status: 1, tvTypes: [], description: null, language: null, iconUrl: null,
    fileSize: null, repositoryUrl: repo.url,
  };
}

vi.mock('../services/cloudstreamService', () => ({
  cloudStreamAvailable: () => true,
  getHome: async () => [],
  getInstalledPlugins: async () => (state.repoPlugins.some((plugin) => plugin.installed)
    ? [{ internalName: 'ext.a', name: 'Ext A', version: 1, isOnline: true, loaded: true, providerCount: 1, extractorCount: 0 }]
    : []),
  getProviders: async () => [],
  getRepositories: async () => [repo],
  getRepositoryPlugins: async () => state.repoPlugins.map((plugin) => ({ ...plugin })),
  addRepository: async () => undefined,
  removeRepository: async (url: string) => { state.removed.push(url); },
  installPlugin: async () => undefined,
  installMissing: async () => undefined,
  uninstallPlugin: async () => undefined,
  updatePlugins: async () => undefined,
  pickPluginFile: async () => undefined,
  setCatalogEnabled: async () => undefined,
  onInstallFinished: () => () => undefined,
  search: async () => [],
}));

import CloudStreamView from '../components/CloudStreamView';

beforeEach(() => {
  state.removed = [];
  state.repoPlugins = [];
});

afterEach(() => cleanup());

describe('CloudStream repository removal', () => {
  it('warns that its extensions are uninstalled before removing', async () => {
    state.repoPlugins = [availablePlugin(true)];
    const notify = vi.fn();
    render(<CloudStreamView onOpenItem={vi.fn()} notify={notify} />);
    fireEvent.click(screen.getByRole('button', { name: /^ManageExtensions, repositories, providers/ }));
    fireEvent.click(screen.getByRole('button', { name: /^Repositories/ }));

    fireEvent.click(await screen.findByRole('button', { name: 'Show extensions in Test Repo' }));
    await screen.findByText('1/1 installed');

    fireEvent.click(screen.getByRole('button', { name: 'Remove Test Repo' }));
    expect(state.removed).toEqual([]);
    expect(screen.getByText(/This also uninstalls 1 extension installed from it/)).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Remove repository' }));
    await waitFor(() => expect(state.removed).toEqual([repo.url]));
    await waitFor(() => expect(notify).toHaveBeenCalledWith(
      'Test Repo removed. Its installed extensions were uninstalled too.',
    ));
  });

  it('removes at once when no extension from it is installed', async () => {
    state.repoPlugins = [availablePlugin(false)];
    const notify = vi.fn();
    render(<CloudStreamView onOpenItem={vi.fn()} notify={notify} />);
    fireEvent.click(screen.getByRole('button', { name: /^ManageExtensions, repositories, providers/ }));
    fireEvent.click(screen.getByRole('button', { name: /^Repositories/ }));

    fireEvent.click(await screen.findByRole('button', { name: 'Show extensions in Test Repo' }));
    await screen.findByText('0/1 installed');

    fireEvent.click(screen.getByRole('button', { name: 'Remove Test Repo' }));
    await waitFor(() => expect(state.removed).toEqual([repo.url]));
    expect(screen.queryByText(/This also uninstalls/)).toBeNull();
  });
});
