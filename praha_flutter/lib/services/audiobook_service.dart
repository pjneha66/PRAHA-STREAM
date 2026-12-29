import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AudiobookException implements Exception {
  final String message;
  const AudiobookException(this.message);

  @override
  String toString() => message;
}

class AudiobookSection {
  final String id;
  final int number;
  final String title;
  final String listenUrl;
  final int seconds;

  const AudiobookSection({
    required this.id,
    required this.number,
    required this.title,
    required this.listenUrl,
    this.seconds = 0,
  });

  String get durationLabel {
    if (seconds <= 0) return '';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }
}

class Audiobook {
  final String id;
  final String title;
  final List<String> authors;
  final String description;
  final String language;
  final int totalSeconds;
  final int sectionCount;
  final String? urlLibrivox;
  final String? urlTextSource;
  final List<AudiobookSection> sections;

  const Audiobook({
    required this.id,
    required this.title,
    this.authors = const [],
    this.description = '',
    this.language = '',
    this.totalSeconds = 0,
    this.sectionCount = 0,
    this.urlLibrivox,
    this.urlTextSource,
    this.sections = const [],
  });

  String get authorsLabel => authors.isEmpty ? 'Unknown author' : authors.join(', ');

  String get totalLabel {
    if (totalSeconds <= 0) return '';
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }
}

/// LibriVox's public API: free public-domain audiobooks, chapter by chapter.
class AudiobookService {
  AudiobookService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const _base = 'https://librivox.org/api/feed/audiobooks';

  static String _cleanText(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var value = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    value = value
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
    return value.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static Audiobook? parseBook(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final title = (json['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) return null;
    final authors = <String>[];
    if (json['authors'] is List) {
      for (final author in json['authors'] as List) {
        if (author is! Map) continue;
        final name = '${author['first_name'] ?? ''} ${author['last_name'] ?? ''}'.trim();
        if (name.isNotEmpty) authors.add(name);
      }
    }
    final sections = <AudiobookSection>[];
    if (json['sections'] is List) {
      for (final section in json['sections'] as List) {
        if (section is! Map) continue;
        final url = (section['listen_url'] ?? '').toString().trim();
        if (!url.startsWith('http')) continue;
        sections.add(AudiobookSection(
          id: (section['id'] ?? '').toString(),
          number: int.tryParse((section['section_number'] ?? '').toString()) ?? sections.length + 1,
          title: (section['title'] ?? '').toString().trim(),
          listenUrl: url,
          seconds: int.tryParse((section['playtime'] ?? '').toString()) ?? 0,
        ));
      }
    }
    return Audiobook(
      id: id,
      title: title,
      authors: authors,
      description: _cleanText(json['description']?.toString()),
      language: (json['language'] ?? '').toString(),
      totalSeconds: int.tryParse((json['totaltimesecs'] ?? '').toString()) ?? 0,
      sectionCount: sections.isNotEmpty
          ? sections.length
          : (int.tryParse((json['num_sections'] ?? '').toString()) ?? 0),
      urlLibrivox: (json['url_librivox'] ?? '').toString().trim().isEmpty ? null : json['url_librivox'].toString(),
      urlTextSource:
          (json['url_text_source'] ?? '').toString().trim().isEmpty ? null : json['url_text_source'].toString(),
      sections: sections,
    );
  }

  Future<List<Audiobook>> _getBooks(Map<String, String> params) async {
    final uri = Uri.parse(_base).replace(queryParameters: {
      'format': 'json',
      'extended': '1',
      ...params,
    });
    http.Response response;
    try {
      response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 22));
    } on TimeoutException {
      throw const AudiobookException('LibriVox took too long to answer.');
    } catch (_) {
      throw const AudiobookException('Could not reach LibriVox.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AudiobookException('LibriVox answered ${response.statusCode}.');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException {
      return const [];
    }
    final books = decoded is Map ? decoded['books'] : null;
    if (books is! List) return const [];
    final out = <Audiobook>[];
    for (final entry in books) {
      if (entry is Map) {
        final parsed = parseBook(Map<String, dynamic>.from(entry));
        if (parsed != null) out.add(parsed);
      }
    }
    return out;
  }

  /// Latest audiobooks when [query] is empty; LibriVox's title and author
  /// filters (both asked, merged, one entry per book) otherwise.
  Future<List<Audiobook>> search(String query, {int limit = 24}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return _getBooks({'limit': '$limit', 'offset': '0'});
    }
    final results = await Future.wait([
      _safe(_getBooks({'title': trimmed, 'limit': '$limit'})),
      _safe(_getBooks({'author': trimmed, 'limit': '$limit'})),
    ]);
    final seen = <String>{};
    final out = <Audiobook>[];
    for (final list in results) {
      for (final book in list) {
        if (seen.add(book.id)) out.add(book);
      }
    }
    return out;
  }

  Future<List<Audiobook>> _safe(Future<List<Audiobook>> future) async {
    try {
      return await future;
    } catch (_) {
      return const [];
    }
  }

  void dispose() => _http.close();
}
