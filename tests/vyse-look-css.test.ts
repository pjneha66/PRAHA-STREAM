import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';

/**
 * VyseTV's look, as it reaches PRAHA: one page haze behind the content, and
 * motion that a device asking for less of it never gets.
 */
describe('VyseTV look', () => {
  const css = readFileSync('index.css', 'utf8');
  const shell = readFileSync('components/Navigation.tsx', 'utf8');

  it('paints the haze behind every page, and never over it', () => {
    expect(css).toContain('.app-haze');
    expect(css).toContain('pointer-events: none');
    // The content sits above the haze: a glow over a card would wash it out.
    expect(css).toContain('.sidebar, .main-column { position: relative; z-index: 1; }');
    // One layer for the whole app, inside the shell.
    expect(shell).toContain('<div className="app-haze" aria-hidden />');
  });

  it('keeps the entrance motion off a device that asked for less', () => {
    const guarded = css.slice(css.indexOf('@media (prefers-reduced-motion: no-preference)'));
    expect(guarded).toContain('.main-content > *');
    expect(guarded).toContain('animation: praha-rise');
    // The keyframes themselves are outside the guard, so the animation is
    // named once and only the rule that runs it is guarded.
    expect(css).toContain('@keyframes praha-rise');
  });

  it('leaves no transform on the page root: a fixed dialog hangs off it', () => {
    // `fill-mode: both` kept an identity transform on `.main-content > *`, and
    // an element with a transform is the containing block of every
    // `position: fixed` dialog inside it: the Live TV sheet mounted 18,000px
    // down a 38,000px page, off the screen.
    expect(guardedLine()).toContain('backwards');
    expect(guardedLine()).not.toContain(' both');
  });

  function guardedLine(): string {
    const guarded = css.slice(css.indexOf('@media (prefers-reduced-motion: no-preference)'));
    return guarded.slice(0, guarded.indexOf('}'));
  }

  it('never leaves an identity transform in the guarded block', () => {
    expect(css).not.toContain('animation: praha-rise 260ms cubic-bezier(.2, 0, 0, 1) both');
  });
});
