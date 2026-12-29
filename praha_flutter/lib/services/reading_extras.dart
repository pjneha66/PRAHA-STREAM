import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Which novel readers a profile reads from (VyseTV's Sources page): the
/// readers that are off are kept by id, the picker offers only the ones on,
/// and empty means every reader is on.
class NovelSourcesService {
  NovelSourcesService._();

  static const String _key = 'praha3.novel.sources';

  static Future<List<String>> readDisabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }

  static bool isEnabled(String id, List<String> disabled) => !disabled.contains(id);

  static Future<List<String>> toggle(String id) async {
    final current = await readDisabled();
    final next = current.contains(id) ? current.where((entry) => entry != id).toList() : [...current, id];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(next));
    } catch (_) {
      // Quota: the choice stands for this session.
    }
    return next;
  }

  static Future<void> enableAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {
      // Nothing to clear.
    }
  }
}

/// Where a reader stopped inside a chapter: one paragraph per (novel, chapter),
/// capped at 400 entries so a shelf stays small.
class NovelPositionService {
  NovelPositionService._();

  static const String _key = 'praha3.novel.positions';
  static const int _maxEntries = 400;

  static String _entryKey(String novelUrl, String chapterUrl) => '$novelUrl|$chapterUrl';

  static Future<Map<String, int>> _readAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, int>{};
      decoded.forEach((key, value) {
        if (value is num && value == value.roundToDouble() && value >= 0) {
          out['$key'] = value.toInt();
        }
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  /// The paragraph a chapter was left on, or 0.
  static Future<int> read(String novelUrl, String chapterUrl) async {
    final all = await _readAll();
    return all[_entryKey(novelUrl, chapterUrl)] ?? 0;
  }

  static Future<void> save(String novelUrl, String chapterUrl, int paragraph) async {
    if (paragraph < 0) return;
    try {
      final all = await _readAll();
      final key = _entryKey(novelUrl, chapterUrl);
      if (all[key] == paragraph) return;
      all[key] = paragraph;
      var kept = all;
      if (all.length > _maxEntries) {
        final entries = all.entries.toList();
        kept = Map<String, int>.fromEntries(entries.sublist(entries.length - _maxEntries));
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(kept));
    } catch (_) {
      // Best-effort: the place just does not survive a restart.
    }
  }

  static Future<void> clear(String novelUrl, String chapterUrl) async {
    try {
      final all = await _readAll();
      all.remove(_entryKey(novelUrl, chapterUrl));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(all));
    } catch (_) {
      // Nothing to clear.
    }
  }
}
