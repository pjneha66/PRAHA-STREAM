import { describe, expect, it } from 'vitest';
import { pbWrite } from '../services/protobuf';
import {
  parseMangaPlusChapters, parseMangaPlusPages, parseMangaPlusTitles,
} from '../services/mangaPlus';
import { pbRead } from '../services/protobuf';

/** A message field: number, then a nested message's bytes. */
function nested(n: number, bytes: Uint8Array): Uint8Array {
  const head: number[] = [];
  let rest = (n << 3) | 2;
  while (rest >= 0x80) { head.push((rest & 0x7f) | 0x80); rest >>>= 7; }
  head.push(rest, bytes.length);
  return new Uint8Array([...head, ...bytes]);
}

const join = (...parts: Uint8Array[]): Uint8Array => {
  const out = new Uint8Array(parts.reduce((total, part) => total + part.length, 0));
  let at = 0;
  for (const part of parts) { out.set(part, at); at += part.length; }
  return out;
};

describe('MANGA Plus, read out of its protobuf', () => {
  it('reads the title list: one group per shelf, each title under field 2', () => {
    const title = (id: number, name: string, order: number) =>
      pbWrite([{ n: 1, v: id }, { n: 2, text: name }, { n: 3, text: 'Author' }, { n: 6, v: order }]);
    // field 1 → field 25 → groups (field 1) → titles (field 2)
    const groups = join(
      nested(1, join(nested(2, title(7, 'One Piece', 3)), nested(2, title(9, 'Dandadan', 1)))),
    );
    const view = nested(25, groups);
    const bytes = nested(1, view);
    expect(parseMangaPlusTitles(bytes).map((entry) => [entry.id, entry.title, entry.order]))
      .toEqual([[7, 'One Piece', 3], [9, 'Dandadan', 1]]);
  });

  it('numbers a chapter from its name, and keeps a numberless one rising', () => {
    const chapter = (id: number, name: string, paid = 0) =>
      pbWrite([{ n: 2, v: id }, { n: 3, text: name }, { n: 16, v: paid }]);
    // Field 38 holds a whole chapter message; field 28 holds groups of them.
    const flat = join(
      nested(38, chapter(101, '#001')),
      nested(38, chapter(102, '#002')),
      // A paid chapter (16 ≥ 2) must not be offered at all.
      nested(38, chapter(103, '#003', 2)),
      // No number in the name: it keeps rising from the one before.
      nested(38, chapter(104, 'ex')),
    );
    const chapters = parseMangaPlusChapters(pbRead(flat), 'https://mangaplus.shueisha.co.jp');
    // The paid chapter is gone, and "ex" rises from the one before it.
    expect(chapters.map((entry) => entry.number)).toEqual([1, 2, 2.1]);
    expect(chapters.map((entry) => entry.url)).toEqual([
      'https://mangaplus.shueisha.co.jp/viewer/101',
      'https://mangaplus.shueisha.co.jp/viewer/102',
      'https://mangaplus.shueisha.co.jp/viewer/104',
    ]);
  });

  it('reads a chapter’s pictures from field 10, in order and without repeats', () => {
    // One page: field 1 holds a message whose field 1 is the URL.
    const page = (url: string) => pbWrite([{ n: 1, text: url }]);
    const view = pbRead(join(
      nested(1, page('https://x/1.jpg')),
      nested(1, page('https://x/2.jpg')),
      nested(1, page('https://x/1.jpg')),
    ));
    expect(parseMangaPlusPages(view)).toEqual(['https://x/1.jpg', 'https://x/2.jpg']);
  });
});
