import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/download_engine.dart';

void main() {
  test('planChunks splits a file over connections with a one-megabyte floor', () {
    final small = planChunks(0);
    expect(small, hasLength(1));
    expect(small.first.end, -1);

    final oneMb = planChunks(1024 * 1024);
    expect(oneMb, hasLength(1));
    expect(oneMb.first.start, 0);
    expect(oneMb.first.end, 1024 * 1024 - 1);

    final big = planChunks(10 * 1024 * 1024, connections: 16);
    expect(big, hasLength(10));
    expect(big.first.start, 0);
    expect(big.last.end, 10 * 1024 * 1024 - 1);
    expect(chunkProgress(big).total, 10 * 1024 * 1024);
  });

  test('remainingChunks trims a part slice and drops a finished one', () {
    final chunks = [
      const DownloadChunk(start: 0, end: 99, done: 100),
      const DownloadChunk(start: 100, end: 199, done: 40),
    ];
    final remaining = remainingChunks(chunks);
    expect(remaining, hasLength(1));
    expect(remaining.first.start, 140);
    expect(remaining.first.end, 199);
    expect(chunkProgress(chunks), (done: 140, total: 200));
  });

  test('advanceChunks lands bytes on the slice they fall in and completes the file', () {
    var chunks = planChunks(200, connections: 1);
    chunks = advanceChunks(chunks, 0, 120);
    expect(chunks.first.done, 120);
    expect(isComplete(chunks), isFalse);
    chunks = advanceChunks(chunks, 50, 150);
    expect(isComplete(chunks), isTrue);
  });

  test('nextTask starts queued work only while fewer than the limit run', () {
    final tasks = [
      const (id: 'a', state: DownloadState.running),
      const (id: 'b', state: DownloadState.queued),
    ];
    expect(
      nextTask<({String id, DownloadState state})>(tasks, 1, id: (t) => t.id, state: (t) => t.state),
      isNull,
    );
    final picked = nextTask<({String id, DownloadState state})>(tasks, 2, id: (t) => t.id, state: (t) => t.state);
    expect(picked?.id, 'b');
  });

  test('retryDelayMs doubles from a second and caps at eight', () {
    expect(retryDelayMs(0), 1000);
    expect(retryDelayMs(1), 2000);
    expect(retryDelayMs(2), 4000);
    expect(retryDelayMs(5), 8000);
  });

  test('readSpeed reads the window and leaves the eta alone when the total is unknown', () {
    final samples = [
      const DownloadSample(0, 0),
      const DownloadSample(500, 1000),
      const DownloadSample(1000, 1500),
      const DownloadSample(2500, 3000),
    ];
    final reading = readSpeed(samples, 3000);
    expect(reading.speed, closeTo(1000, 0.01));
    expect(reading.eta, closeTo(0.5, 0.01));
    expect(readSpeed(samples, 0).eta, isNull);
    expect(readSpeed([const DownloadSample(5, 0)], 100).speed, 0);
  });

  test('formatting matches Gopeed’s panel and task labels read right', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(4.2 * 1024 * 1024), '4.2 MB');
    expect(formatSpeed(1024 * 1024), '1.0 MB/s');
    expect(formatEta(null), '—');
    expect(formatEta(42), '0:42');
    expect(formatEta(725), '12:05');
    expect(formatEta(3725), '1:02:05');
    expect(taskLabel(DownloadState.running), 'Downloading');
    expect(taskLabel(DownloadState.waiting), 'Waiting to retry');
    expect(isFinished(DownloadState.done), isTrue);
    expect(canResume(DownloadState.paused), isTrue);
    expect(canResume(DownloadState.running), isFalse);
  });
}
