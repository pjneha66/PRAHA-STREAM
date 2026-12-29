import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'download_engine.dart';

/// One download on the device: what to fetch, how far it got, and where the
/// file lives. The decisions (ranges, retries, speed) come from
/// `download_engine.dart`, a port of Gopeed's engine.
class DownloadTask {
  final String id;
  final String url;
  final String title;
  final Map<String, String> headers;
  final String? subtitle;
  final String? posterUrl;
  final int addedAt;
  int totalBytes;
  int doneBytes;
  DownloadState state;
  String? error;
  String? filePath;
  List<DownloadChunk> chunks;
  int retries;

  DownloadTask({
    required this.id,
    required this.url,
    required this.title,
    this.headers = const {},
    this.subtitle,
    this.posterUrl,
    required this.addedAt,
    this.totalBytes = 0,
    this.doneBytes = 0,
    this.state = DownloadState.queued,
    this.error,
    this.filePath,
    this.chunks = const [],
    this.retries = 0,
  });

  double get progress => totalBytes > 0 ? (doneBytes / totalBytes).clamp(0, 1).toDouble() : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        'headers': headers,
        'subtitle': subtitle,
        'poster': posterUrl,
        'added': addedAt,
        'total': totalBytes,
        'done': doneBytes,
        'state': state.name,
        'error': error,
        'path': filePath,
        'chunks': [for (final chunk in chunks) chunk.toJson()],
        'retries': retries,
      };

  static DownloadTask? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final url = json['url'] as String?;
    final title = json['title'] as String?;
    if (id == null || url == null || title == null) return null;
    final stateName = json['state'] as String?;
    final state = DownloadState.values.firstWhere(
      (value) => value.name == stateName,
      orElse: () => DownloadState.paused,
    );
    return DownloadTask(
      id: id,
      url: url,
      title: title,
      headers: (json['headers'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? const {},
      subtitle: json['subtitle'] as String?,
      posterUrl: json['poster'] as String?,
      addedAt: (json['added'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total'] as num?)?.toInt() ?? 0,
      doneBytes: (json['done'] as num?)?.toInt() ?? 0,
      state: state == DownloadState.running ? DownloadState.queued : state,
      error: json['error'] as String?,
      filePath: json['path'] as String?,
      chunks: (json['chunks'] as List?)
              ?.whereType<Map>()
              .map((entry) => DownloadChunk.tryFromJson(Map<String, dynamic>.from(entry)))
              .whereType<DownloadChunk>()
              .toList() ??
          const [],
      retries: (json['retries'] as num?)?.toInt() ?? 0,
    );
  }
}

class _PausedSignal implements Exception {}

class _Running {
  final HttpClient client;
  bool cancelled = false;
  bool paused = false;
  final List<DownloadSample> samples = [];
  _Running(this.client);
}

/// Downloads straight to the app's documents folder, with Gopeed's decisions:
/// a range per connection, resume from the bytes already on disk, a queue with
/// a running limit, retry waits, and a live speed and time left.
class DownloadManager extends ChangeNotifier {
  DownloadManager._(this._prefs, this._tasks, this._directory);

  static const String _prefsKey = 'praha3.downloads';
  static const int _maxRunning = 2;
  static const int _connections = 8;
  static const List<String> _playableExtensions = [
    'mp4', 'mkv', 'webm', 'mov', 'm4v', 'avi', 'ts', 'm3u8', 'mp3', 'm4a', 'flac', 'wav', 'ogg', 'opus',
  ];

  final SharedPreferences _prefs;
  final List<DownloadTask> _tasks;
  final Directory _directory;
  final Map<String, _Running> _running = {};
  final Map<String, Timer> _notifyTimers = {};
  Timer? _saveTimer;
  bool _disposed = false;

  static Future<DownloadManager> load({Directory? directory}) async {
    final prefs = await SharedPreferences.getInstance();
    Directory dir;
    if (directory != null) {
      dir = directory;
    } else {
      try {
        final docs = await getApplicationDocumentsDirectory();
        dir = Directory('${docs.path}/praha_downloads');
      } catch (_) {
        dir = Directory('${Directory.systemTemp.path}/praha_downloads');
      }
    }
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
    } catch (_) {
      // A missing folder only stops new downloads; the list still loads.
    }
    final tasks = <DownloadTask>[];
    try {
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final task = DownloadTask.tryFromJson(Map<String, dynamic>.from(entry));
            if (task != null) tasks.add(task);
          }
        }
      }
    } catch (_) {
      tasks.clear();
    }
    final manager = DownloadManager._(prefs, tasks, dir);
    return manager;
  }

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);

  bool get hasActive => _tasks.any((task) => task.state == DownloadState.running || task.state == DownloadState.queued);

  int get runningCount => _tasks.where((task) => task.state == DownloadState.running).length;

  DownloadTask? find(String id) {
    for (final task in _tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  DownloadReading readingFor(DownloadTask task) {
    final running = _running[task.id];
    if (running == null || task.state != DownloadState.running) {
      return const DownloadReading(0, null);
    }
    return readSpeed(running.samples, task.totalBytes);
  }

  bool isPlayable(DownloadTask task) {
    final path = task.filePath;
    if (path == null || task.state != DownloadState.done) return false;
    final ext = path.split('.').last.toLowerCase();
    return _playableExtensions.contains(ext);
  }

  static String _sanitize(String value) {
    final clean = value.replaceAll(RegExp(r'[^A-Za-z0-9 _.-]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.isEmpty ? 'download' : clean;
  }

  static String _extensionFor(String url, String? contentType) {
    final path = Uri.tryParse(url)?.path ?? '';
    final last = path.split('/').last;
    final dot = last.lastIndexOf('.');
    if (dot > 0 && dot < last.length - 1) {
      final ext = last.substring(dot + 1).toLowerCase();
      if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) && _playableExtensions.contains(ext)) return ext;
    }
    final type = (contentType ?? '').toLowerCase();
    if (type.contains('mpegurl') || type.contains('m3u8')) return 'm3u8';
    if (type.contains('matroska')) return 'mkv';
    if (type.contains('webm')) return 'webm';
    if (type.contains('quicktime')) return 'mov';
    if (type.contains('audio/mpeg')) return 'mp3';
    if (type.contains('audio/')) return 'm4a';
    if (type.contains('mpeg')) return 'ts';
    return 'mp4';
  }

  bool supports(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  /// Adds a URL to the queue. Returns the task's id, or null when it is not an
  /// HTTP URL or is already in the list.
  String? enqueue(
    String url, {
    required String title,
    Map<String, String> headers = const {},
    String? subtitle,
    String? posterUrl,
    String? referer,
  }) {
    if (!supports(url)) return null;
    if (_tasks.any((task) => task.url == url && task.state != DownloadState.error)) return null;
    final mergedHeaders = <String, String>{...headers};
    if (referer != null && referer.isNotEmpty && !mergedHeaders.containsKey('Referer')) {
      mergedHeaders['Referer'] = referer;
    }
    final id = 'dl${DateTime.now().millisecondsSinceEpoch}';
    final ext = _extensionFor(url, null);
    final file = File('${_directory.path}/${id}_${_sanitize(title)}.$ext');
    final task = DownloadTask(
      id: id,
      url: url,
      title: title.trim().isEmpty ? url : title.trim(),
      headers: mergedHeaders,
      subtitle: subtitle,
      posterUrl: posterUrl,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      filePath: file.path,
    );
    _tasks.insert(0, task);
    _persist();
    _notify();
    _pump();
    return id;
  }

  void pause(String id) {
    final task = find(id);
    if (task == null) return;
    if (task.state == DownloadState.running) {
      _running[id]?.paused = true;
      return;
    }
    if (task.state == DownloadState.queued || task.state == DownloadState.waiting) {
      task.state = DownloadState.paused;
      _persist();
      _notify();
      _pump();
    }
  }

  void resume(String id) {
    final task = find(id);
    if (task == null || !canResume(task.state)) return;
    task.state = DownloadState.queued;
    task.error = null;
    task.retries = 0;
    _persist();
    _notify();
    _pump();
  }

  Future<void> cancel(String id) async {
    final task = find(id);
    if (task == null) return;
    final running = _running[id];
    if (running != null) {
      running.cancelled = true;
      running.client.close(force: true);
    }
    _tasks.removeWhere((entry) => entry.id == id);
    _persist();
    _notify();
    final path = task.filePath;
    if (path != null) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // The file may already be gone.
      }
    }
    _pump();
  }

  Future<void> remove(String id) => cancel(id);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _notifyThrottled(String taskId) {
    if (_notifyTimers.containsKey(taskId)) return;
    _notifyTimers[taskId] = Timer(const Duration(milliseconds: 200), () {
      _notifyTimers.remove(taskId);
      _notify();
    });
  }

  void _persist() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      _prefs.setString(_prefsKey, jsonEncode([for (final task in _tasks) task.toJson()]));
    });
  }

  void _persistNow() {
    _saveTimer?.cancel();
    _prefs.setString(_prefsKey, jsonEncode([for (final task in _tasks) task.toJson()]));
  }

  void _pump() {
    if (_disposed) return;
    var running = _tasks.where((task) => task.state == DownloadState.running).length;
    for (final task in List<DownloadTask>.from(_tasks)) {
      if (running >= _maxRunning) break;
      if (task.state != DownloadState.queued) continue;
      running += 1;
      _start(task);
    }
  }

  void _start(DownloadTask task) {
    task.state = DownloadState.running;
    task.error = null;
    _notify();
    _persist();
    _run(task);
  }

  Future<void> _run(DownloadTask task) async {
    var attempt = 0;
    while (true) {
      if (_disposed || task.state != DownloadState.running) return;
      final client = HttpClient();
      final running = _Running(client);
      _running[task.id] = running;
      try {
        await _download(task, running);
        _running.remove(task.id);
        client.close(force: true);
        if (running.paused) {
          task.state = DownloadState.paused;
          _persistNow();
          _notify();
          _pump();
          return;
        }
        task.state = DownloadState.done;
        task.error = null;
        task.doneBytes = task.totalBytes > 0 ? task.totalBytes : task.doneBytes;
        _persistNow();
        _notify();
        _pump();
        return;
      } catch (error) {
        _running.remove(task.id);
        client.close(force: true);
        if (_disposed) return;
        if (running.paused) {
          task.state = DownloadState.paused;
          task.error = null;
          _persistNow();
          _notify();
          _pump();
          return;
        }
        if (running.cancelled) {
          _pump();
          return;
        }
        attempt += 1;
        task.retries = attempt;
        if (attempt > kMaxRetries) {
          task.state = DownloadState.error;
          task.error = error is Exception ? error.toString().replaceFirst('Exception: ', '') : 'The download stopped.';
          _persistNow();
          _notify();
          _pump();
          return;
        }
        task.state = DownloadState.waiting;
        task.error = 'Waiting to retry';
        _persistNow();
        _notify();
        await Future.delayed(Duration(milliseconds: retryDelayMs(attempt - 1)));
        if (_disposed) return;
        if (task.state != DownloadState.waiting) {
          _pump();
          return;
        }
        task.state = DownloadState.running;
        task.error = null;
        _notify();
      }
    }
  }

  Future<void> _download(DownloadTask task, _Running running) async {
    final path = task.filePath;
    if (path == null) throw Exception('No file name');
    final file = File(path);
    final uri = Uri.parse(task.url);

    // First run: ask the server whether it supports ranges and how big it is.
    if (task.chunks.isEmpty) {
      var length = 0;
      var acceptRanges = false;
      String? mime;
      try {
        final probe = await running.client.openUrl('HEAD', uri);
        probe.followRedirects = true;
        _applyHeaders(probe, task.headers);
        final probeResponse = await probe.close().timeout(const Duration(seconds: 15));
        await probeResponse.drain<void>();
        length = probeResponse.contentLength;
        acceptRanges = (probeResponse.headers.value('accept-ranges') ?? '').toLowerCase().contains('bytes');
        mime = probeResponse.headers.contentType?.mimeType;
      } catch (_) {
        // Some servers refuse HEAD; the GET below answers with a status instead.
      }
      if (mime != null) _maybeRename(task, mime);
      if (length <= 0) {
        task.chunks = const [DownloadChunk(start: 0, end: -1)];
        task.totalBytes = 0;
      } else {
        task.totalBytes = length;
        task.chunks = acceptRanges
            ? planChunks(length, connections: _connections)
            : [DownloadChunk(start: 0, end: length - 1)];
        final raf = await file.open(mode: FileMode.write);
        await raf.truncate(length);
        await raf.close();
      }
      _persistNow();
    } else if (task.totalBytes > 0 && !await file.exists()) {
      // The file was cleared by the system: start over.
      task.chunks = const [];
      task.doneBytes = 0;
      await _download(task, running);
      return;
    }

    final chunks = List<DownloadChunk>.from(task.chunks);
    final total = task.totalBytes;
    var done = chunkProgress(chunks).done;
    task.doneBytes = done;
    _notify();

    if (chunks.length == 1 && chunks.first.end < 0) {
      await _streamOpen(task, running, file, chunks, 0);
      return;
    }

    final started = DateTime.now();
    running.samples
      ..clear()
      ..add(DownloadSample(done, 0));

    void landed(int bytes) {
      done += bytes;
      task.doneBytes = total > 0 ? math.min(total, done) : done;
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      running.samples.add(DownloadSample(done, elapsed));
      if (running.samples.length > 16) running.samples.removeAt(0);
      task.chunks = List<DownloadChunk>.from(chunks);
      _notifyThrottled(task.id);
      _persist();
    }

    var nextIndex = 0;
    Future<void> worker() async {
      while (true) {
        if (running.paused || running.cancelled) throw _PausedSignal();
        var index = nextIndex;
        while (index < chunks.length && chunks[index].done >= chunkLength(chunks[index])) {
          index += 1;
        }
        nextIndex = index;
        if (index >= chunks.length) return;
        final slice = chunks[index];
        final from = slice.start + slice.done;
        final request = await running.client.openUrl('GET', uri);
        request.followRedirects = true;
        _applyHeaders(request, task.headers);
        request.headers.set('Range', 'bytes=$from-${slice.end}');
        final response = await request.close();
        if (response.statusCode != 206 && response.statusCode != 200) {
          await response.drain<void>();
          throw Exception('The server answered ${response.statusCode}.');
        }
        var wrote = 0;
        final raf = await file.open(mode: FileMode.append);
        try {
          await for (final data in response) {
            if (running.paused || running.cancelled) throw _PausedSignal();
            var bytes = data;
            if (response.statusCode == 200) {
              // A server that ignored the range sends the whole file from 0:
              // skip the part that is already on disk.
              final have = chunks[index].done;
              if (have >= bytes.length) {
                chunks[index] = chunks[index].copyWith(done: have + bytes.length);
                landed(bytes.length);
                continue;
              }
              bytes = bytes.sublist(have);
            }
            final current = chunks[index];
            final room = chunkLength(current) - current.done;
            if (room <= 0) break;
            if (bytes.length > room) bytes = bytes.sublist(0, room);
            if (bytes.isEmpty) continue;
            final offset = current.start + current.done;
            await raf.setPosition(offset);
            await raf.writeFrom(bytes);
            wrote += bytes.length;
            chunks[index] = current.copyWith(done: current.done + bytes.length);
            landed(bytes.length);
            if (chunks[index].done >= chunkLength(chunks[index])) break;
          }
        } finally {
          await raf.close();
        }
        if (wrote == 0 || chunks[index].done < chunkLength(slice)) {
          if (running.paused || running.cancelled) throw _PausedSignal();
          throw Exception('The connection closed early.');
        }
      }
    }

    final workers = math.min(_connections, chunks.length);
    try {
      await Future.wait(List.generate(workers, (_) => worker()));
    } on _PausedSignal {
      task.chunks = List<DownloadChunk>.from(chunks);
      task.doneBytes = chunkProgress(chunks).done;
      _persistNow();
      if (running.cancelled) return;
      rethrow;
    }
    task.chunks = List<DownloadChunk>.from(chunks);
    task.doneBytes = chunkProgress(chunks).done;
    if (total > 0 && !isComplete(chunks)) {
      throw Exception('The connection closed early.');
    }
  }

  Future<void> _streamOpen(
    DownloadTask task,
    _Running running,
    File file,
    List<DownloadChunk> chunks,
    int startOffset,
  ) async {
    final uri = Uri.parse(task.url);
    final request = await running.client.openUrl('GET', uri);
    request.followRedirects = true;
    _applyHeaders(request, task.headers);
    if (startOffset > 0) request.headers.set('Range', 'bytes=$startOffset-');
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.drain<void>();
      throw Exception('The server answered ${response.statusCode}.');
    }
    final append = startOffset > 0 && response.statusCode == 206;
    if (response.contentLength > 0 && task.totalBytes <= 0) task.totalBytes = response.contentLength;
    final raf = await file.open(mode: FileMode.append);
    try {
      await raf.setPosition(append ? startOffset : 0);
      var seen = startOffset;
      var sinceNotify = 0;
      await for (final data in response) {
        if (running.paused || running.cancelled) throw _PausedSignal();
        await raf.writeFrom(data);
        seen += data.length;
        sinceNotify += data.length;
        task.doneBytes = seen;
        if (task.totalBytes > 0 && seen > task.totalBytes) task.totalBytes = seen;
        if (sinceNotify > 128 * 1024) {
          sinceNotify = 0;
          await raf.flush();
          _notifyThrottled(task.id);
          _persist();
        }
      }
      task.chunks = [DownloadChunk(start: 0, end: seen - 1, done: seen)];
      task.doneBytes = seen;
    } finally {
      await raf.close();
    }
  }

  void _maybeRename(DownloadTask task, String mime) {
    final path = task.filePath;
    if (path == null) return;
    final ext = path.split('.').last.toLowerCase();
    final better = _extensionFor(task.url, mime);
    if (better == ext) return;
    if (ext != 'mp4' && ext != 'ts') return;
    final next = '${path.substring(0, path.length - ext.length - 1)}.$better';
    if (next == path) return;
    try {
      final old = File(path);
      if (old.existsSync()) old.renameSync(next);
      task.filePath = next;
    } catch (_) {
      // Keep the old name; the content is unchanged.
    }
  }

  void _applyHeaders(HttpClientRequest request, Map<String, String> headers) {
    headers.forEach((key, value) {
      if (key.toLowerCase() == 'range') return;
      try {
        request.headers.set(key, value);
      } catch (_) {
        // A header the platform refuses is skipped rather than failing.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    for (final running in _running.values) {
      running.cancelled = true;
      running.client.close(force: true);
    }
    _running.clear();
    for (final timer in _notifyTimers.values) {
      timer.cancel();
    }
    _notifyTimers.clear();
    _saveTimer?.cancel();
    super.dispose();
  }
}
