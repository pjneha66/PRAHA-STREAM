// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { cleanup, fireEvent, render, screen } from '@testing-library/react';

vi.mock('../services/collectionsStore', () => ({
  readCollections: vi.fn(() => []),
  saveCollections: vi.fn(),
}));
vi.mock('../services/searchHistory', () => ({
  readSearchHistory: () => [],
  clearSearchHistory: () => undefined,
}));

import LibraryView from '../components/LibraryView';
import DiscoverView from '../components/DiscoverView';
import { readCollections, saveCollections } from '../services/collectionsStore';
import { DEFAULT_DISCOVER_FILTERS } from '../data/defaults';
import type { MediaItem } from '../types';

const item = (id: string, title: string, source: MediaItem['source']): MediaItem => ({
  id, title, source, type: 'movie', poster: '', overview: '', genres: [], year: '2024', rating: 7,
});

const libraryProps = {
  watchlist: [item('tmdb:1', 'Saved One', 'tmdb')],
  history: [],
  profileName: 'PJ',
  onSelect: vi.fn(),
  onPlay: vi.fn(),
  onResumeEntry: vi.fn(),
  onRemoveHistory: vi.fn(),
  onToggleWatchlist: vi.fn(),
  onExplore: vi.fn(),
  onClearHistory: vi.fn(),
  compact: false,
};

beforeEach(() => {
  vi.mocked(readCollections).mockReturnValue([{ name: 'Fav', ids: ['tmdb:1'] }]);
  vi.mocked(saveCollections).mockClear();
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
});

describe('Library collections', () => {
  it('asks before deleting a collection; a cancelled confirm keeps it', () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    render(<LibraryView {...libraryProps} />);
    fireEvent.click(screen.getByRole('button', { name: /^Fav/ }), { shiftKey: true });
    expect(confirm).toHaveBeenCalledTimes(1);
    expect(saveCollections).not.toHaveBeenCalled();

    confirm.mockReturnValue(true);
    fireEvent.click(screen.getByRole('button', { name: /^Fav/ }), { shiftKey: true });
    expect(saveCollections).toHaveBeenCalledWith([]);
  });
});

describe('Discover source filter', () => {
  const base = {
    loading: false, loadingMore: false, hasMore: false, error: '', query: '',
    onFiltersChange: vi.fn(), onLoadMore: vi.fn(), watchlist: [] as MediaItem[],
    tmdbReady: true, onSelect: vi.fn(), onToggleWatchlist: vi.fn(),
    onClearSearch: vi.fn(), onOpenSettings: vi.fn(), compact: false,
  };

  it('"Your sources" hides TMDB and IMDx results but keeps catalog sources', () => {
    render(<DiscoverView
      {...base}
      items={[item('tmdb:1', 'Tmdb Title', 'tmdb'), item('imdx:2', 'Imdx Title', 'imdx'), item('anicore:3', 'Anime Title', 'anicore')]}
      filters={{ ...DEFAULT_DISCOVER_FILTERS, source: 'stremio' }}
    />);
    expect(screen.queryByText('Imdx Title')).toBeNull();
    expect(screen.queryByText('Tmdb Title')).toBeNull();
    expect(screen.getAllByText('Anime Title').length).toBeGreaterThan(0);
  });

  it('explains the off switch instead of "No stories found" when IMDx is the chosen source', () => {
    render(<DiscoverView
      {...base}
      tmdbReady={false}
      imdxEnabled={false}
      items={[]}
      filters={{ ...DEFAULT_DISCOVER_FILTERS, source: 'imdx' }}
    />);
    expect(screen.getByText('IMDx is switched off')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Open settings' }));
    expect(base.onOpenSettings).toHaveBeenCalled();
  });
});
