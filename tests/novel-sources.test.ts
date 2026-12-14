// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  enableAllNovelSources, isNovelSourceEnabled, readDisabledNovelSources, toggleNovelSource,
} from '../services/novelSources';

const KEY = 'praha.novel.sources.v1';

describe('novel sources, the Sources page', () => {
  afterEach(() => localStorage.removeItem(KEY));

  it('reads every reader as on until one is switched off', () => {
    expect(readDisabledNovelSources()).toEqual([]);
    expect(isNovelSourceEnabled('readnovelfull')).toBe(true);
  });

  it('switches one reader off and back on, and keeps the choice', () => {
    expect(toggleNovelSource('novgo')).toEqual(['novgo']);
    expect(isNovelSourceEnabled('novgo')).toBe(false);
    // Another reader is untouched by it.
    expect(isNovelSourceEnabled('wanderinginn')).toBe(true);
    expect(JSON.parse(localStorage.getItem(KEY) as string)).toEqual(['novgo']);
    expect(toggleNovelSource('novgo')).toEqual([]);
    expect(isNovelSourceEnabled('novgo')).toBe(true);
  });

  it('keeps a plugin source off by its own key', () => {
    const key = 'plugin:https://repo.example/plugins/novels.js';
    toggleNovelSource(key);
    expect(isNovelSourceEnabled(key)).toBe(false);
    expect(isNovelSourceEnabled('plugin:https://other.example/x.js')).toBe(true);
  });

  it('turns everything back on', () => {
    toggleNovelSource('readnovelfull');
    toggleNovelSource('novgo');
    enableAllNovelSources();
    expect(readDisabledNovelSources()).toEqual([]);
  });

  it('self-heals from a corrupt store rather than failing', () => {
    localStorage.setItem(KEY, 'not json');
    expect(readDisabledNovelSources()).toEqual([]);
    localStorage.setItem(KEY, JSON.stringify(['ok', 4, null]));
    expect(readDisabledNovelSources()).toEqual(['ok']);
  });
});
