// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { clearNovelPosition, readNovelPosition, saveNovelPosition } from '../services/novelPosition';

const KEY = 'praha.novel.positions.v1';

describe('where a reader stopped in a chapter', () => {
  beforeEach(() => localStorage.removeItem(KEY));
  afterEach(() => localStorage.removeItem(KEY));

  it('starts at the top, and remembers a paragraph', () => {
    expect(readNovelPosition('local:abc', 'local:abc#0')).toBe(0);
    saveNovelPosition('local:abc', 'local:abc#0', 12);
    expect(readNovelPosition('local:abc', 'local:abc#0')).toBe(12);
  });

  it('keeps one place per chapter, not one per book', () => {
    saveNovelPosition('local:abc', 'local:abc#0', 3);
    saveNovelPosition('local:abc', 'local:abc#1', 9);
    expect(readNovelPosition('local:abc', 'local:abc#0')).toBe(3);
    expect(readNovelPosition('local:abc', 'local:abc#1')).toBe(9);
    // Another book of the same chapter name is a different place.
    expect(readNovelPosition('local:xyz', 'local:abc#0')).toBe(0);
  });

  it('forgets one chapter and leaves the rest', () => {
    saveNovelPosition('a', 'a#0', 4);
    saveNovelPosition('a', 'a#1', 5);
    clearNovelPosition('a', 'a#0');
    expect(readNovelPosition('a', 'a#0')).toBe(0);
    expect(readNovelPosition('a', 'a#1')).toBe(5);
  });

  it('refuses a place that is not a paragraph number, and heals a corrupt store', () => {
    saveNovelPosition('a', 'a#0', -3);
    saveNovelPosition('a', 'a#0', Number.NaN);
    expect(readNovelPosition('a', 'a#0')).toBe(0);
    localStorage.setItem(KEY, 'not json');
    expect(readNovelPosition('a', 'a#0')).toBe(0);
    saveNovelPosition('a', 'a#0', 2);
    expect(readNovelPosition('a', 'a#0')).toBe(2);
  });
});
