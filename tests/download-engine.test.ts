import { describe, expect, it } from 'vitest';
import {
  advanceChunks, canResume, chunkProgress, DEFAULT_CONNECTIONS, formatBytes, formatEta, formatSpeed,
  isComplete, isFinished, MIN_CHUNK_BYTES, nextTask, planChunks, readSpeed, remainingChunks,
  retryDelayMs, TASK_LABELS, type Sample,
} from '../services/downloadEngine';

/** Gopeed's engine: ranges over connections, resume, a queue and a speed. */
describe('Gopeed download engine', () => {
  it('splits a file over sixteen connections, no slice under a megabyte', () => {
    const big = planChunks(160 * 1024 * 1024);
    expect(big).toHaveLength(DEFAULT_CONNECTIONS);
    expect(big[0]).toEqual({ start: 0, end: 10 * 1024 * 1024 - 1, done: 0 });
    expect(big[big.length - 1].end).toBe(160 * 1024 * 1024 - 1);

    // A small file gets as many slices as a megabyte each allows, never more.
    const small = planChunks(3 * 1024 * 1024);
    expect(small).toHaveLength(3);
    for (const chunk of small) expect(chunk.end - chunk.start + 1).toBeGreaterThanOrEqual(MIN_CHUNK_BYTES);

    // A length the server never sent is one open range.
    expect(planChunks(0)).toEqual([{ start: 0, end: -1, done: 0 }]);
  });

  it('resumes from where each slice stopped', () => {
    let chunks = planChunks(8 * 1024 * 1024, 4);
    chunks = advanceChunks(chunks, chunks[0].start, 1024);
    chunks = advanceChunks(chunks, chunks[2].start, 1024 * 1024);
    const remaining = remainingChunks(chunks);
    expect(remaining).toHaveLength(4);
    expect(remaining[0].start).toBe(1024);
    expect(chunkProgress(chunks).done).toBe(1024 + 1024 * 1024);
    expect(isComplete(chunks)).toBe(false);

    // A slice already finished is not fetched again.
    const finished = chunks.map((chunk) => ({ ...chunk, done: chunk.end - chunk.start + 1 }));
    expect(remainingChunks(finished)).toEqual([]);
    expect(isComplete(finished)).toBe(true);
  });

  it('starts the next queued task while the list is not full', () => {
    const tasks = [
      { id: 'a', state: 'running' as const },
      { id: 'b', state: 'queued' as const },
      { id: 'c', state: 'queued' as const },
    ];
    expect(nextTask(tasks, 2)?.id).toBe('b');
    expect(nextTask(tasks, 1)).toBeNull();
    // A finished task is never started again, and a paused one waits for a tap.
    expect(nextTask([{ id: 'a', state: 'done' }, { id: 'b', state: 'paused' }], 4)).toBeNull();
  });

  it('waits longer for each retry, from a second to eight', () => {
    expect(retryDelayMs(0)).toBe(1000);
    expect(retryDelayMs(1)).toBe(2000);
    expect(retryDelayMs(3)).toBe(8000);
    expect(retryDelayMs(9)).toBe(8000);
  });

  it('reads a speed and a time left from the samples it has seen', () => {
    const samples: Sample[] = [
      { bytes: 0, at: 0 },
      { bytes: 2 * 1024 * 1024, at: 1000 },
      { bytes: 4 * 1024 * 1024, at: 2000 },
    ];
    const reading = readSpeed(samples, 10 * 1024 * 1024);
    expect(reading.speed).toBeCloseTo(2 * 1024 * 1024, -3);
    expect(reading.eta).toBeCloseTo(3, 0);
    // One sample cannot tell a speed, and neither can a total nobody knows.
    expect(readSpeed([samples[1]], 0)).toEqual({ speed: 0, eta: null });
    expect(readSpeed(samples, 0).eta).toBeNull();
  });

  it('writes bytes, speed and time left as its panel does', () => {
    expect(formatBytes(512)).toBe('512 B');
    expect(formatBytes(4.2 * 1024 * 1024)).toBe('4.2 MB');
    expect(formatBytes(1536 * 1024 * 1024)).toBe('1.5 GB');
    expect(formatBytes(0)).toBe('0 B');
    expect(formatSpeed(4 * 1024 * 1024)).toBe('4.0 MB/s');
    expect(formatEta(42)).toBe('0:42');
    expect(formatEta(725)).toBe('12:05');
    expect(formatEta(3725)).toBe('1:02:05');
    expect(formatEta(null)).toBe('—');
  });

  it('names every state, and knows which ones a resume can take', () => {
    expect(Object.keys(TASK_LABELS)).toHaveLength(6);
    expect(TASK_LABELS.waiting).toBe('Waiting to retry');
    expect(isFinished('done')).toBe(true);
    expect(isFinished('error')).toBe(true);
    expect(isFinished('running')).toBe(false);
    expect(canResume('paused')).toBe(true);
    expect(canResume('error')).toBe(true);
    expect(canResume('running')).toBe(false);
  });
});
