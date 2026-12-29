import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;

import 'js_sandbox.dart';

/// One long-lived JavaScript sandbox for the bundled React engines
/// (`assets/js/engines.js`: film scrapers, PlayTorrio, Flow/YouTube and the
/// extra comic/manga sources). Calls are serialized through a queue, because
/// the sandbox's completion flags are single per runtime.
class EngineHost {
  EngineHost._();

  static final EngineHost instance = EngineHost._();

  JsSandbox? _sandbox;
  String? _tmdbKey;
  Future<void> _queue = Future<void>.value();

  Future<T> run<T>(
    String function,
    List<Object?> args, {
    String? tmdbKey,
    Duration timeout = const Duration(seconds: 45),
  }) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final sandbox = await _ensure(tmdbKey);
        final result = await sandbox.invoke(function, args, timeout: timeout);
        completer.complete(result as T);
      } catch (error, stack) {
        // A timed-out engine leaves stale promises behind; start clean next time.
        _reset();
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  void _reset() {
    try {
      _sandbox?.dispose();
    } catch (_) {
      // Disposing twice is harmless.
    }
    _sandbox = null;
  }

  Future<JsSandbox> _ensure(String? tmdbKey) async {
    final existing = _sandbox;
    if (existing != null && _tmdbKey == tmdbKey) return existing;
    _reset();
    final sandbox = await JsSandbox.create(tmdbKey: tmdbKey);
    await sandbox.loadScript(await rootBundle.loadString('assets/js/engines.js'));
    _sandbox = sandbox;
    _tmdbKey = tmdbKey;
    return sandbox;
  }
}
