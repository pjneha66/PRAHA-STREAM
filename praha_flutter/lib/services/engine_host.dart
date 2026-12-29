import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'js_sandbox.dart';

/// One long-lived JavaScript sandbox for the bundled React engines
/// (`assets/js/engines.js`: film scrapers, PlayTorrio, Flow/YouTube, the extra
/// comic/manga sources, the rule scrapers and the extension ecosystems). Calls
/// are serialized through a queue, because the sandbox's completion flags are
/// single per runtime.
///
/// The bundles' `localStorage` (installed ecosystems, their settings, rule
/// configs…) is kept on device under [storageKey], so a choice made in one
/// call is still there in the next one and after a restart.
class EngineHost {
  EngineHost._();

  static final EngineHost instance = EngineHost._();

  static const String storageKey = 'praha3.engines.storage';

  JsSandbox? _sandbox;
  String? _tmdbKey;
  Future<void> _queue = Future<void>.value();
  Map<String, Object?> _storage = {};
  bool _storageLoaded = false;

  Future<T> run<T>(
    String function,
    List<Object?> args, {
    String? tmdbKey,
    Duration timeout = const Duration(seconds: 45),
  }) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        await _loadStorage();
        final sandbox = await _ensure(tmdbKey);
        final result = await sandbox.invoke(function, args, storage: _storage, timeout: timeout);
        await _saveStorage(sandbox.lastStorage);
        completer.complete(result as T);
      } catch (error, stack) {
        // A timed-out engine leaves stale promises behind; start clean next time.
        _reset();
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> _loadStorage() async {
    if (_storageLoaded) return;
    _storageLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) _storage = Map<String, Object?>.from(decoded);
    } catch (_) {
      _storage = {};
    }
  }

  Future<void> _saveStorage(Map<String, Object?> next) async {
    var changed = next.length != _storage.length;
    if (!changed) {
      for (final entry in next.entries) {
        if (_storage[entry.key] != entry.value) {
          changed = true;
          break;
        }
      }
    }
    _storage = Map<String, Object?>.from(next);
    if (!changed) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, jsonEncode(_storage));
    } catch (_) {
      // Storage failure keeps the values for this session only.
    }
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
