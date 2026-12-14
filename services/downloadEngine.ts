// Gopeed's download engine, as decisions PRAHA's Downloads tab can use.
//
// Ported from https://github.com/GopeedLab/gopeed (`pkg/download`): a task is
// split into ranges over several connections, each range resumes from where it
// stopped, a task waits while the list is full, and the panel reads a speed
// and a time left from the bytes it has seen. The downloading itself stays
// native, where the files are; what lives here is what the engine decides.

export type TaskState = 'queued' | 'running' | 'paused' | 'waiting' | 'done' | 'error';

/** One connection's slice of the file, in bytes. */
export interface Chunk {
  start: number;
  end: number;
  /** Bytes of this slice already on disk. */
  done: number;
}

/** How Gopeed splits a task: 16 connections, no slice under a megabyte. */
export const DEFAULT_CONNECTIONS = 16;
export const MIN_CHUNK_BYTES = 1024 * 1024;

/**
 * Splits [total] bytes over [connections] ranges. A file too small to give
 * every connection a range of MIN_CHUNK_BYTES gets as many as it can, and a total
 * of zero gives one open range (a length the server did not send).
 */
export function planChunks(total: number, connections = DEFAULT_CONNECTIONS): Chunk[] {
  if (!Number.isFinite(total) || total <= 0) return [{ start: 0, end: -1, done: 0 }];
  const count = Math.max(1, Math.min(connections, Math.ceil(total / MIN_CHUNK_BYTES)));
  const size = Math.ceil(total / count);
  const chunks: Chunk[] = [];
  for (let index = 0; index < count; index += 1) {
    const start = index * size;
    if (start >= total) break;
    chunks.push({ start, end: Math.min(total, start + size) - 1, done: 0 });
  }
  return chunks;
}

/** The slices still to fetch: a finished slice is left out, a part one trimmed. */
export function remainingChunks(chunks: readonly Chunk[]): Chunk[] {
  return chunks
    .filter((chunk) => chunk.done < chunkLength(chunk))
    .map((chunk) => ({ start: chunk.start + chunk.done, end: chunk.end, done: 0 }));
}

export function chunkLength(chunk: Chunk): number {
  return chunk.end < chunk.start ? 0 : chunk.end - chunk.start + 1;
}

/** How much of [chunks] is on disk, and how much there is in all. */
export function chunkProgress(chunks: readonly Chunk[]): { done: number; total: number } {
  let done = 0;
  let total = 0;
  for (const chunk of chunks) {
    done += Math.min(chunk.done, chunkLength(chunk));
    total += chunkLength(chunk);
  }
  return { done, total };
}

/** A part of [chunks] has landed: its bytes go on the slice they fall in. */
export function advanceChunks(chunks: readonly Chunk[], start: number, bytes: number): Chunk[] {
  return chunks.map((chunk) => {
    const length = chunkLength(chunk);
    if (!length || bytes <= 0) return { ...chunk };
    const from = Math.max(start, chunk.start);
    const to = Math.min(start + bytes, chunk.end + 1);
    if (to <= from) return { ...chunk };
    const landed = Math.min(length, chunk.done + (to - from));
    return { ...chunk, done: Math.max(chunk.done, landed) };
  });
}

export function isComplete(chunks: readonly Chunk[]): boolean {
  const { done, total } = chunkProgress(chunks);
  return total > 0 && done >= total;
}

/**
 * Which queued task starts when one finishes: the first in the order they were
 * added, while fewer than [limit] are running — Gopeed's `maxRunning`.
 */
export function nextTask<T extends { id: string; state: TaskState }>(
  tasks: readonly T[],
  limit: number,
): T | null {
  const running = tasks.filter((task) => task.state === 'running').length;
  if (running >= Math.max(1, limit)) return null;
  return tasks.find((task) => task.state === 'queued') ?? null;
}

/** A task that failed is retried a few times before it is left in error. */
export const MAX_RETRIES = 3;

export function retryDelayMs(attempt: number): number {
  // The wait doubles per attempt, from a second to eight: a server that is down
  // is not hammered with the same request every second.
  const capped = Math.min(MAX_RETRIES, Math.max(0, Math.floor(attempt)));
  return 1000 * 2 ** capped;
}

export interface Sample {
  bytes: number;
  /** When it was read, in ms. */
  at: number;
}

export interface Reading {
  /** Bytes per second over the last window. */
  speed: number;
  /** Seconds left at that speed, or `null` when the total is unknown. */
  eta: number | null;
}

/**
 * A speed and a time left from the last few samples: Gopeed's panel reads the
 * last second, and keeps the earlier reading when a poll lands too soon to tell.
 */
export function readSpeed(samples: readonly Sample[], total: number, windowMs = 1500): Reading {
  const usable = samples.filter((sample) => Number.isFinite(sample.bytes));
  if (usable.length < 2) return { speed: 0, eta: null };
  const last = usable[usable.length - 1];
  let first = usable[0];
  for (let index = usable.length - 1; index >= 0; index -= 1) {
    first = usable[index];
    if (last.at - first.at >= windowMs) break;
  }
  const seconds = (last.at - first.at) / 1000;
  if (seconds <= 0) return { speed: 0, eta: null };
  const speed = Math.max(0, (last.bytes - first.bytes) / seconds);
  if (!speed || !Number.isFinite(total) || total <= 0 || last.bytes >= total) {
    return { speed, eta: null };
  }
  return { speed, eta: Math.max(0, (total - last.bytes) / speed) };
}

/** A byte count as Gopeed writes it: `512 B`, `4.2 MB`, `1.5 GB`. */
export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = bytes;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return `${unit === 0 ? Math.round(value) : value.toFixed(1)} ${units[unit]}`;
}

/** A speed as its panel writes it: `4.2 MB/s`. */
export function formatSpeed(speed: number): string {
  return `${formatBytes(Math.max(0, speed))}/s`;
}

/** A time left as its panel writes it: `0:42`, `12:05`, `1:02:05`. */
export function formatEta(eta: number | null): string {
  if (eta === null || !Number.isFinite(eta) || eta <= 0) return '—';
  const total = Math.round(eta);
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const seconds = total % 60;
  if (hours) return `${hours}:${String(minutes).padStart(2, '0')}:${String(seconds).padStart(2, '0')}`;
  return `${minutes}:${String(seconds).padStart(2, '0')}`;
}

/** A task's state as the Downloads tab writes it. */
export const TASK_LABELS: Record<TaskState, string> = {
  queued: 'Queued',
  running: 'Downloading',
  paused: 'Paused',
  waiting: 'Waiting to retry',
  done: 'Complete',
  error: 'Failed',
};

/** A task that has finished in any way, and one that still has work to do. */
export function isFinished(state: TaskState): boolean {
  return state === 'done' || state === 'error';
}

export function canResume(state: TaskState): boolean {
  return state === 'paused' || state === 'waiting' || state === 'error';
}
