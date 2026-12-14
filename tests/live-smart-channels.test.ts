// @vitest-environment jsdom
import { beforeEach, describe, expect, it } from 'vitest';
import {
  addSmartRule, readSmartRules, removeSmartRule, smartMatchesFeatured, smartMatchingItems,
} from '../services/liveTv';
import { HardcodedChannels } from '../services/liveTv/hardcodedChannels';
import type { FavoriteChannel } from '../services/liveTv/liveFavorites';
import type { HardcodedChannel } from '../services/liveTv/models';
import type { M3uPlaylist } from '../services/liveTv/models';

/** VyseTV's smart groups: a name and its words over the catalogue and the lists. */
describe('smart channel groups', () => {
  beforeEach(() => localStorage.clear());

  it('keeps a group by its own key, and replaces one of the same name', () => {
    expect(addSmartRule('Motorsports!', [' F1 ', 'MotoGP', '']).map((rule) => rule.id)).toEqual(['motorsports']);
    expect(readSmartRules()).toEqual([{ id: 'motorsports', label: 'Motorsports!', keywords: ['F1', 'MotoGP'] }]);
    // The same label is the same group: its words are what changed.
    addSmartRule('Motorsports!', ['F1', 'IndyCar']);
    expect(readSmartRules()).toEqual([{ id: 'motorsports', label: 'Motorsports!', keywords: ['F1', 'IndyCar'] }]);
    expect(removeSmartRule('motorsports')).toEqual([]);
    expect(readSmartRules()).toEqual([]);
  });

  it('drops a group with no name or no words', () => {
    expect(addSmartRule('', ['F1'])).toEqual([]);
    expect(addSmartRule('Motorsports', ['  ', ''])).toEqual([]);
  });

  it('gathers the built-in channels the words match, and honours their exclusions', () => {
    const rule = { id: 'motorsports', label: 'Motorsports', keywords: ['F1'] };
    const f1 = HardcodedChannels.all.find((channel) => channel.id === 'f1')!;
    expect(smartMatchesFeatured(rule, f1)).toBe(true);

    // A channel's own exclusions travel with the rule: "ESPN2" answers to
    // "espn2", never to the "espn hd" that "ESPN HD" is.
    const espn: HardcodedChannel = {
      id: 'espn',
      name: 'ESPN HD',
      shortName: 'ESPN',
      category: 'Sports',
      keywords: ['espn hd'],
      exclude: ['espn2'],
      gradient: ['#FFCC0000', '#FF1A1A1A'],
    };
    const espnRule = { id: 'espn', label: 'ESPN', keywords: ['espn hd'] };
    expect(smartMatchesFeatured(espnRule, espn)).toBe(true);
    expect(smartMatchesFeatured(espnRule, { ...espn, name: 'ESPN2 HD', shortName: 'ESPN2' })).toBe(false);
  });

  it('lists the favourites first, then the playlists, one entry per stream', () => {
    const favourite: FavoriteChannel = {
      key: 'm3u:https://stream.example/f1-a',
      title: 'F1 Live',
      url: 'https://stream.example/f1-a',
      from: 'My IPTV',
    };
    const playlist: M3uPlaylist = {
      id: 'pl',
      name: 'My IPTV',
      sourceUrl: 'https://list.example/playlist.m3u',
      updatedAt: 1,
      channels: [
        { name: 'Sky Sports F1 HD', url: 'https://stream.example/f1-a', tvgName: 'SKY F1' },
        { name: 'MotoGP Live', url: 'https://stream.example/motogp' },
        { name: 'BBC One', url: 'https://stream.example/bbc1' },
      ],
    };
    const rule = { id: 'motorsports', label: 'Motorsports', keywords: ['F1', 'MotoGP'] };
    const items = smartMatchingItems(rule, [playlist], [favourite]);
    // The favourite is the same stream as the playlist's first channel: once.
    expect(items.map((item) => item.url)).toEqual([
      'https://stream.example/f1-a',
      'https://stream.example/motogp',
    ]);
    expect(items[1].subtitle).toBe('My IPTV');
  });
});
