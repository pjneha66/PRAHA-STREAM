import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';

const css = readFileSync('components/radio-view.css', 'utf8');

describe('radio bar on phones', () => {
  it('floats above the bottom navigation instead of under it', () => {
    // The nav is fixed at z-index 60 and stands --mobile-nav-height above
    // --mobile-nav-bottom. A bar pinned to bottom: 14px at z-index 40 vanished
    // behind it, Play and Close included.
    const phoneBlock = css.slice(css.indexOf('@media (max-width: 680px)'));
    expect(phoneBlock).toContain('.radio-bar');
    expect(phoneBlock).toContain(
      'bottom: calc(var(--mobile-nav-bottom) + var(--mobile-nav-height) + 8px)',
    );
  });

  it('leaves room under the last card for the bar and the nav together', () => {
    expect(css).toContain('padding-bottom: 176px');
    expect(css).toContain('padding: 14px 12px 176px');
  });
});
