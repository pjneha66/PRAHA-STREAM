import 'dart:math' as math;

/// Gopeed's download engine, as decisions the Downloads screen can use.
///
/// Port of the React app's `services/downloadEngine.ts`: a task is split into
/// ranges over several connections, each range resumes from where it stopped, a
/// task waits while the list is full, and the panel reads a speed and a time
/// left from the bytes it has seen.
enum DownloadState { queued, running, paused, waiting, done, error }

/// One connection's slice of the file, in bytes.
class DownloadChunk {
  final int start;
  final int end;
  /// Bytes of this slice already on disk.
  final int done;
  const DownloadChunk({required this.start, required this.end, this.done = 0});

  DownloadChunk copyWith({int? done}) => DownloadChunk(start: start, end: end, done: done ?? this.done);

  Map<String, dynamic> toJson() => {'start': start, 'end': end, 'done': done};

  static DownloadChunk? tryFromJson(Map<String, dynamic> json) {
    final start = (json['start'] as num?)?.toInt();
    final end = (json['end'] as num?)?.toInt();
    if (start == null || end == null) return null;
    return DownloadChunk(start: start, end: end, done: (json['done'] as num?)?.toInt() ?? 0);
  }
}

/// How Gopeed splits a task: 16 connections, no slice under a megabyte.
const int kDefaultConnections = 16;
const int kMinChunkBytes = 1024 * 1024;

/// Splits [total] bytes over [connections] ranges. A file too small to give
/// every connection a range of [kMinChunkBytes] gets as many as it can, and a
/// total of zero gives one open range (a length the server did not send).
List<DownloadChunk> planChunks(int total, {int connections = kDefaultConnections}) {
  if (total <= 0) return const [DownloadChunk(start: 0, end: -1)];
  final count = math.max(1, math.min(connections, (total / kMinChunkBytes).ceil()));
  final size = (total / count).ceil();
  final chunks = <DownloadChunk>[];
  for (var index = 0; index < count; index += 1) {
    final start = index * size;
    if (start >= total) break;
    chunks.add(DownloadChunk(start: start, end: math.min(total, start + size) - 1));
  }
  return chunks;
}

int chunkLength(DownloadChunk chunk) => chunk.end < chunk.start ? 0 : chunk.end - chunk.start + 1;

/// The slices still to fetch: a finished slice is left out, a part one trimmed.
List<DownloadChunk> remainingChunks(List<DownloadChunk> chunks) => [
      for (final chunk in chunks)
        if (chunk.done < chunkLength(chunk)) DownloadChunk(start: chunk.start + chunk.done, end: chunk.end),
    ];

/// How much of [chunks] is on disk, and how much there is in all.
({int done, int total}) chunkProgress(List<DownloadChunk> chunks) {
  var done = 0;
  var total = 0;
  for (final chunk in chunks) {
    final length = chunkLength(chunk);
    done += math.min(chunk.done, length);
    total += length;
  }
  return (done: done, total: total);
}

/// A part of [chunks] has landed: its bytes go on the slice they fall in.
List<DownloadChunk> advanceChunks(List<DownloadChunk> chunks, int start, int bytes) {
  return chunks.map((chunk) {
    final length = chunkLength(chunk);
    if (length <= 0 || bytes <= 0) return chunk.copyWith();
    final from = math.max(start, chunk.start);
    final to = math.min(start + bytes, chunk.end + 1);
    if (to <= from) return chunk.copyWith();
    final landed = math.min(length, chunk.done + (to - from));
    return chunk.copyWith(done: math.max(chunk.done, landed));
  }).toList();
}

bool isComplete(List<DownloadChunk> chunks) {
  final progress = chunkProgress(chunks);
  return progress.total > 0 && progress.done >= progress.total;
}

/// Which queued task starts when one finishes: the first in the order they were
/// added, while fewer than [limit] are running — Gopeed's `maxRunning`.
T? nextTask<T>(List<T> tasks, int limit, {required String Function(T) id, required DownloadState Function(T) state}) {
  final running = tasks.where((task) => state(task) == DownloadState.running).length;
  if (running >= math.max(1, limit)) return null;
  for (final task in tasks) {
    if (state(task) == DownloadState.queued) return task;
  }
  return null;
}

/// A task that failed is retried a few times before it is left in error.
const int kMaxRetries = 3;

int retryDelayMs(int attempt) {
  final capped = math.min(kMaxRetries, math.max(0, attempt.floor()));
  return 1000 * math.pow(2, capped).toInt();
}

class DownloadSample {
  final int bytes;
  /// When it was read, in ms.
  final int at;
  const DownloadSample(this.bytes, this.at);
}

class DownloadReading {
  /// Bytes per second over the last window.
  final double speed;
  /// Seconds left at that speed, or `null` when the total is unknown.
  final double? eta;
  const DownloadReading(this.speed, this.eta);
}

/// A speed and a time left from the last few samples: Gopeed's panel reads the
/// last second, and keeps the earlier reading when a poll lands too soon.
DownloadReading readSpeed(List<DownloadSample> samples, int total, {int windowMs = 1500}) {
  if (samples.length < 2) return const DownloadReading(0, null);
  final last = samples.last;
  var first = samples.first;
  for (var index = samples.length - 1; index >= 0; index -= 1) {
    first = samples[index];
    if (last.at - first.at >= windowMs) break;
  }
  final seconds = (last.at - first.at) / 1000;
  if (seconds <= 0) return const DownloadReading(0, null);
  final speed = math.max(0.0, (last.bytes - first.bytes) / seconds);
  if (speed == 0 || total <= 0 || last.bytes >= total) return DownloadReading(speed, null);
  return DownloadReading(speed, math.max(0.0, (total - last.bytes) / speed));
}

/// A byte count as Gopeed writes it: `512 B`, `4.2 MB`, `1.5 GB`.
String formatBytes(num bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return unit == 0 ? '${value.round()} ${units[unit]}' : '${value.toStringAsFixed(1)} ${units[unit]}';
}

/// A speed as its panel writes it: `4.2 MB/s`.
String formatSpeed(num speed) => '${formatBytes(math.max(0, speed))}/s';

/// A time left as its panel writes it: `0:42`, `12:05`, `1:02:05`.
String formatEta(double? eta) {
  if (eta == null || eta <= 0) return '—';
  final total = eta.round();
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// A task's state as the Downloads screen writes it.
String taskLabel(DownloadState state) => switch (state) {
      DownloadState.queued => 'Queued',
      DownloadState.running => 'Downloading',
      DownloadState.paused => 'Paused',
      DownloadState.waiting => 'Waiting to retry',
      DownloadState.done => 'Complete',
      DownloadState.error => 'Failed',
    };

/// A task that has finished in any way, and one that still has work to do.
bool isFinished(DownloadState state) => state == DownloadState.done || state == DownloadState.error;

bool canResume(DownloadState state) =>
    state == DownloadState.paused || state == DownloadState.waiting || state == DownloadState.error;
