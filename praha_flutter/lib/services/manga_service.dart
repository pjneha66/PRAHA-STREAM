import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class MangaException implements Exception {
  final String message;
  const MangaException(this.message);

  @override
  String toString() => message;
}

class MangaTitle {
  final String id;
  final String title;
  final String summary;
  final String? coverUrl;
  final String? year;
  final String? status;
  final List<String> genres;

  const MangaTitle({
    required this.id,
    required this.title,
    this.summary = '',
    this.coverUrl,
    this.year,
    this.status,
    this.genres = const [],
  });
}

class MangaChapter {
  final String id;
  final String title;
  final String language;

  const MangaChapter({required this.id, required this.title, this.language = 'en'});
}

class MangaDetailResult {
  final MangaTitle info;
  final String? author;
  final List<MangaChapter> chapters;

  const MangaDetailResult({required this.info, this.author, this.chapters = const []});
}

/// MangaDex's public JSON API — the manga reader the React app also ships
/// (services/mangaDexService.ts). Direct requests work inside the app; no key
/// is needed.
class MangaService {
  MangaService({http.Client? httpClient, this.apiBase = 'https://api.mangadex.org'})
      : _http = httpClient ?? http.Client();

  static const String coversBase = 'https://uploads.mangadex.org/covers';
  static const int pageSize = 24;

  final http.Client _http;
  final String apiBase;

  static const _headers = {'User-Agent': 'PRAHA-STREAM', 'accept': 'application/json'};

  Future<dynamic> _get(String path, Map<String, dynamic> query) async {
    final uri = Uri.parse('$apiBase$path').replace(queryParameters: query);
    http.Response response;
    try {
      response = await _http.get(uri, headers: _headers).timeout(const Duration(seconds: 16));
    } on TimeoutException {
      throw const MangaException('MangaDex took too long to answer.');
    } catch (_) {
      throw const MangaException('Could not reach MangaDex. Check your connection.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MangaException('MangaDex answered ${response.statusCode}.');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const MangaException('MangaDex returned unreadable data.');
    }
  }

  static String? _localized(dynamic values) {
    if (values is! Map) return null;
    final en = values['en'];
    if (en is String && en.trim().isNotEmpty) return en.trim();
    for (final entry in values.values) {
      if (entry is String && entry.trim().isNotEmpty) return entry.trim();
    }
    return null;
  }

  static String _stripHtml(String value) => value.replaceAll(RegExp(r'<[^>]+>'), '').trim();

  static MangaTitle? mapManga(Map<String, dynamic> manga) {
    final id = (manga['id'] ?? '').toString().trim();
    if (id.isEmpty) return null;
    final attributes = manga['attributes'];
    if (attributes is! Map) return null;
    String? title = _localized(attributes['title']);
    if (title == null && attributes['altTitles'] is List) {
      for (final entry in attributes['altTitles'] as List) {
        title ??= _localized(entry);
      }
    }
    title ??= _localized(attributes['title']);
    title ??= 'MangaDex title';

    String? coverFile;
    final relationships = manga['relationships'];
    if (relationships is List) {
      for (final rel in relationships) {
        if (rel is Map && rel['type'] == 'cover_art' && rel['attributes'] is Map) {
          final file = (rel['attributes'] as Map)['fileName'];
          if (file is String && file.isNotEmpty) coverFile = file;
        }
      }
    }
    final genres = <String>[];
    if (attributes['tags'] is List) {
      for (final tag in attributes['tags'] as List) {
        if (tag is Map && tag['attributes'] is Map) {
          final name = _localized((tag['attributes'] as Map)['name']);
          if (name != null) genres.add(name);
        }
      }
    }
    final summaryRaw = _localized(attributes['description']) ?? '';
    return MangaTitle(
      id: id,
      title: title,
      summary: _stripHtml(summaryRaw),
      coverUrl: coverFile == null ? null : '$coversBase/$id/${Uri.encodeComponent(coverFile)}.256.jpg',
      year: attributes['year']?.toString(),
      status: attributes['status']?.toString(),
      genres: genres,
    );
  }

  /// Popular (default) or latest chapters, optionally filtered by a title query.
  Future<List<MangaTitle>> catalog({
    String query = '',
    bool latest = false,
    int offset = 0,
    String language = 'en',
  }) async {
    final params = <String, dynamic>{
      'limit': '$pageSize',
      'offset': '$offset',
      'hasAvailableChapters': 'true',
      'includes[]': ['cover_art'],
      'contentRating[]': ['safe', 'suggestive'],
    };
    if (language != 'all') params['availableTranslatedLanguage[]'] = language;
    if (query.trim().isNotEmpty) {
      params['title'] = query.trim();
    } else {
      params[latest ? 'order[latestUploadedChapter]' : 'order[followedCount]'] = 'desc';
    }
    final json = await _get('/manga', params);
    final data = json is Map ? json['data'] : null;
    if (data is! List) return const [];
    final out = <MangaTitle>[];
    for (final entry in data) {
      if (entry is Map) {
        final mapped = mapManga(Map<String, dynamic>.from(entry));
        if (mapped != null) out.add(mapped);
      }
    }
    return out;
  }

  Future<MangaDetailResult> detail(String id, {String language = 'en'}) async {
    final infoJson = await _get('/manga/${Uri.encodeComponent(id)}', {
      'includes[]': ['cover_art', 'author'],
    });
    final data = infoJson is Map ? infoJson['data'] : null;
    if (data is! Map) throw const MangaException('MangaDex has no record for that title.');
    final info = mapManga(Map<String, dynamic>.from(data));
    if (info == null) throw const MangaException('MangaDex returned an unreadable title.');
    String? author;
    if (data['relationships'] is List) {
      for (final rel in data['relationships'] as List) {
        if (rel is Map && rel['type'] == 'author' && rel['attributes'] is Map) {
          final name = (rel['attributes'] as Map)['name'];
          if (name is String && name.trim().isNotEmpty) {
            author = name.trim();
            break;
          }
        }
      }
    }

    final params = <String, dynamic>{
      'limit': '500',
      'offset': '0',
      'includeExternalUrl': '0',
      'order[volume]': 'asc',
      'order[chapter]': 'asc',
      'contentRating[]': ['safe', 'suggestive'],
    };
    if (language != 'all') params['translatedLanguage[]'] = language;
    final feedJson = await _get('/manga/${Uri.encodeComponent(id)}/feed', params);
    final feedData = feedJson is Map ? feedJson['data'] : null;
    final chapters = <MangaChapter>[];
    if (feedData is List) {
      for (final entry in feedData) {
        if (entry is! Map) continue;
        final attributes = entry['attributes'];
        if (attributes is! Map) continue;
        final pages = attributes['pages'];
        final external = attributes['externalUrl'];
        if (pages is! int || pages <= 0) continue;
        if (external is String && external.isNotEmpty) continue;
        final chapterId = (entry['id'] ?? '').toString();
        if (chapterId.isEmpty) continue;
        final number = attributes['chapter']?.toString();
        final titlePart = attributes['title']?.toString();
        final label = [
          if (number != null && number.trim().isNotEmpty) 'Chapter ${number.trim()}',
          if (titlePart != null && titlePart.trim().isNotEmpty) titlePart.trim(),
        ].join(' · ');
        chapters.add(MangaChapter(
          id: chapterId,
          title: label.isEmpty ? 'Oneshot' : label,
          language: attributes['translatedLanguage']?.toString() ?? language,
        ));
      }
    }
    return MangaDetailResult(info: info, author: author, chapters: chapters);
  }

  /// Page image URLs for one chapter, from MangaDex's at-home server.
  Future<List<String>> pages(String chapterId) async {
    final json = await _get('/at-home/server/${Uri.encodeComponent(chapterId)}', {'forcePort443': 'true'});
    if (json is! Map) throw const MangaException('MangaDex returned no pages.');
    final baseUrl = (json['baseUrl'] ?? '').toString();
    final chapter = json['chapter'];
    if (!baseUrl.startsWith('https://') || chapter is! Map) {
      throw const MangaException('MangaDex returned an invalid image server.');
    }
    final hash = (chapter['hash'] ?? '').toString();
    final data = chapter['data'];
    if (hash.isEmpty || data is! List || data.isEmpty) {
      throw const MangaException('This chapter has no pages.');
    }
    return [
      for (final file in data)
        if (file is String) '$baseUrl/data/${Uri.encodeComponent(hash)}/${Uri.encodeComponent(file)}',
    ];
  }

  void dispose() => _http.close();
}
