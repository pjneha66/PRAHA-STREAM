// The equalizer and the boost, on the player's own audio element.
//
// MeeTune applies its ten bands live (Web Audio, one peaking filter each) and
// carries a volume over 100% with a gain node after them. A browser without Web
// Audio, or an element already fed by another graph, keeps playing without the
// equalizer rather than losing the song.

import { boostGain, EQ_BANDS, clampGain } from './equalizer';

interface Graph {
  context: AudioContext;
  filters: BiquadFilterNode[];
  gain: GainNode;
}

const graphs = new WeakMap<HTMLMediaElement, Graph>();
/** The element that failed to get a graph, so it is not retried per render. */
const failed = new WeakSet<HTMLMediaElement>();

function audioContext(): typeof AudioContext | null {
  const scope = globalThis as unknown as { AudioContext?: typeof AudioContext; webkitAudioContext?: typeof AudioContext };
  return scope.AudioContext ?? scope.webkitAudioContext ?? null;
}

/** Whether this device can carry the equalizer at all. */
export function audioGraphAvailable(): boolean {
  return audioContext() !== null;
}

function graphFor(element: HTMLMediaElement): Graph | null {
  const existing = graphs.get(element);
  if (existing) return existing;
  if (failed.has(element)) return null;
  const Context = audioContext();
  if (!Context) return null;
  try {
    const context = new Context();
    const source = context.createMediaElementSource(element);
    const filters = EQ_BANDS.map((frequency) => {
      const filter = context.createBiquadFilter();
      filter.type = 'peaking';
      filter.frequency.value = frequency;
      filter.Q.value = 1;
      filter.gain.value = 0;
      return filter;
    });
    const gain = context.createGain();
    let node: AudioNode = source;
    for (const filter of filters) {
      node.connect(filter);
      node = filter;
    }
    node.connect(gain);
    gain.connect(context.destination);
    const graph = { context, filters, gain };
    graphs.set(element, graph);
    return graph;
  } catch {
    // The element already belongs to another graph, or the context is shut.
    failed.add(element);
    return null;
  }
}

/**
 * Applies [bands] (dB, one per `EQ_BANDS` centre) to [element]. A context
 * that a browser suspended until the next gesture resumes here; a failure is
 * silent, because a song that plays without the equalizer beats a silent one.
 */
export function applyEqualizer(element: HTMLMediaElement | null, bands: readonly number[]): void {
  if (!element) return;
  const graph = graphFor(element);
  if (!graph) return;
  bands.forEach((gain, index) => {
    const filter = graph.filters[index];
    if (filter) filter.gain.value = clampGain(gain);
  });
  void graph.context.resume?.().catch(() => undefined);
}

/** Applies a volume of 0 to 2, the part above 1 as the boost after the bands. */
export function applyVolumeBoost(element: HTMLMediaElement | null, volume: number): void {
  if (!element) return;
  const graph = graphFor(element);
  if (!graph) return;
  graph.gain.gain.value = boostGain(volume);
}

/** The element's graph is dropped when the element is; kept for a clear API. */
export function releaseAudioGraph(element: HTMLMediaElement | null): void {
  if (!element) return;
  const graph = graphs.get(element);
  if (!graph) return;
  graphs.delete(element);
  void graph.context.close?.().catch(() => undefined);
}
