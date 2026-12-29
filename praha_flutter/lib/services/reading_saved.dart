import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'reading_engines.dart';

/// The reading list: saved comics/manga from the extra sources, kept on device.
class SavedReading {
  final ReadingTitle title;
  final String source;
  final int savedAt;

  const SavedReading({required this.title, required this.source, required this.savedAt});

  Map<String, dynamic> toJson() => {
        'source': source,
        'savedAt': savedAt,
        'title': {
          'id': title.id,
          'slug': title.slug,
          'detailPath': title.detailPath,
          'title': title.title,
          'poster': title.poster,
          'summary': title.summary,
          'comicType': title.comicType,
          'genres': title.genres,
          'source': title.source,
          'sourceUrl': title.sourceUrl,
        },
      };

  static SavedReading? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final source = '${raw['source'] ?? ''}';
    final title = raw['title'] is Map ? ReadingTitle.tryFromJson(Map<String, dynamic>.from(raw['title'] as Map)) : null;
    if (source.isEmpty || title == null) return null;
    return SavedReading(title: title, source: source, savedAt: (raw['savedAt'] as num?)?.toInt() ?? 0);
  }
}

class ReadingSavedService {
  static const String key = 'praha3.reading.saved';

  static Future<List<SavedReading>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map(SavedReading.tryFromJson).whereType<SavedReading>().toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isSaved(String source, String id) async =>
      (await list()).any((entry) => entry.source == source && entry.title.id == id);

  static Future<bool> toggle(String source, ReadingTitle title) async {
    final entries = (await list()).toList();
    final index = entries.indexWhere((entry) => entry.source == source && entry.title.id == title.id);
    bool added;
    if (index >= 0) {
      entries.removeAt(index);
      added = false;
    } else {
      entries.insert(0, SavedReading(title: title, source: source, savedAt: DateTime.now().millisecondsSinceEpoch));
      added = true;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode([for (final entry in entries.take(200)) entry.toJson()]));
    return added;
  }
}
