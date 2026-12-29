import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class BooksException implements Exception {
  final String message;
  const BooksException(this.message);

  @override
  String toString() => message;
}

/// One Project Gutenberg book, as Gutendex describes it.
class BookResult {
  final int id;
  final String title;
  final List<String> authors;
  final String? coverUrl;
  final String? textUrl;
  final String? htmlUrl;
  final List<String> subjects;
  final String language;
  final int downloads;

  const BookResult({
    required this.id,
    required this.title,
    this.authors = const [],
    this.coverUrl,
    this.textUrl,
    this.htmlUrl,
    this.subjects = const [],
    this.language = 'en',
    this.downloads = 0,
  });

  String get authorsLabel => authors.isEmpty ? 'Unknown author' : authors.join(', ');
}

/// Project Gutenberg's catalog through the public Gutendex API.
class BooksService {
  BooksService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const _base = 'https://gutendex.com/books';

  static BookResult? parseGutendex(Map<String, dynamic> json) {
    final id = json['id'];
    final title = (json['title'] ?? '').toString().trim();
    if (id is! int || title.isEmpty) return null;
    final authors = <String>[];
    if (json['authors'] is List) {
      for (final author in json['authors'] as List) {
        if (author is Map && author['name'] is String) authors.add((author['name'] as String).trim());
      }
    }
    String? cover;
    String? textUrl;
    String? htmlUrl;
    final formats = json['formats'];
    if (formats is Map) {
      for (final entry in formats.entries) {
        final key = entry.key.toString();
        final value = entry.value?.toString() ?? '';
        if (!value.startsWith('http')) continue;
        if (key.startsWith('image/jpeg')) cover = value;
        if (key.startsWith('text/plain')) {
          if (textUrl == null || key.contains('utf-8')) textUrl = value;
        }
        if (key.startsWith('text/html') && htmlUrl == null) htmlUrl = value;
      }
    }
    final subjects = <String>[];
    if (json['subjects'] is List) {
      subjects.addAll((json['subjects'] as List).whereType<String>().take(6));
    }
    final languages = json['languages'];
    final language = (languages is List && languages.isNotEmpty) ? languages.first.toString() : 'en';
    return BookResult(
      id: id,
      title: title,
      authors: authors,
      coverUrl: cover,
      textUrl: textUrl,
      htmlUrl: htmlUrl,
      subjects: subjects,
      language: language,
      downloads: json['download_count'] is num ? (json['download_count'] as num).toInt() : 0,
    );
  }

  Future<List<BookResult>> _query(Map<String, String> params) async {
    final uri = Uri.parse(_base).replace(queryParameters: params);
    http.Response response;
    try {
      response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 16));
    } on TimeoutException {
      throw const BooksException('The book catalog took too long to answer.');
    } catch (_) {
      throw const BooksException('Could not reach the book catalog.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BooksException('The book catalog answered ${response.statusCode}.');
    }
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const BooksException('The book catalog returned unreadable data.');
    }
    final results = json is Map ? json['results'] : null;
    if (results is! List) return const [];
    final out = <BookResult>[];
    for (final entry in results) {
      if (entry is Map) {
        final parsed = parseGutendex(Map<String, dynamic>.from(entry));
        if (parsed != null) out.add(parsed);
      }
    }
    return out;
  }

  /// Popular books when [query] is empty, otherwise a title/author search.
  Future<List<BookResult>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return _query({'sort': 'popular'});
    return _query({'search': trimmed});
  }

  /// The book's plain text, with Project Gutenberg's licence header and footer
  /// stripped so the reader opens straight on chapter one.
  Future<String> fetchText(BookResult book) async {
    final url = book.textUrl;
    if (url == null || url.isEmpty) {
      throw const BooksException('This edition has no plain-text copy.');
    }
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const BooksException('The book text took too long to download.');
    } catch (_) {
      throw const BooksException('Could not download this book.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw BooksException('The book download answered ${response.statusCode}.');
    }
    return extractGutenbergBody(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  static String extractGutenbergBody(String raw) {
    var text = raw.replaceAll('\r\n', '\n');
    final start = RegExp(r'\*\*\*\s*START OF (?:THE|THIS) PROJECT GUTENBERG EBOOK[^\n]*', caseSensitive: false).firstMatch(text);
    if (start != null) text = text.substring(start.end);
    final end = RegExp(r'\*\*\*\s*END OF (?:THE|THIS) PROJECT GUTENBERG EBOOK[^\n]*', caseSensitive: false).firstMatch(text);
    if (end != null) text = text.substring(0, end.start);
    return text.trim();
  }

  /// Splits a book's plain text into reader paragraphs.
  static List<String> paragraphs(String text) {
    return text
        .split(RegExp(r'\n\s*\n'))
        .map((block) => block.trim())
        .where((block) => block.isNotEmpty)
        .toList();
  }

  void dispose() => _http.close();
}
