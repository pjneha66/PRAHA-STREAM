import 'dart:convert';

import 'package:http/http.dart' as http;

class ArchiveException implements Exception {
  final String message;
  const ArchiveException(this.message);
  @override
  String toString() => message;
}

/// One Internet Archive / Open Library book or comic.
class ArchiveBook {
  final String id;
  final String title;
  final List<String> authors;
  final String? year;
  final String? coverUrl;
  final String? identifier;
  final String? openLibraryKey;
  final String source;
  final String? note;
  final bool restricted;

  const ArchiveBook({
    required this.id,
    required this.title,
    this.authors = const [],
    this.year,
    this.coverUrl,
    this.identifier,
    this.openLibraryKey,
    this.source = 'archive',
    this.note,
    this.restricted = false,
  });
}

class ArchiveBookFile {
  final String name;
  final String format;
  final String url;
  final int? sizeBytes;

  const ArchiveBookFile({required this.name, required this.format, required this.url, this.sizeBytes});

  bool get readable => RegExp(r'^(PDF|EPUB|CBZ)$').hasMatch(format);
}

class ArchiveCollection {
  final String id;
  final String name;
  final String query;

  const ArchiveCollection({required this.id, required this.name, required this.query});
}

const List<String> folkscanomyComicSubjects = [
  'comic', 'comics', 'manga', 'mangá', 'cómic', 'cómics', 'webcomic', 'webcomics',
  '"web comic"', '"fan comic"', 'fancomic', '"mini-comic"', '"comic book"', '"comic books"',
  '"comic strip"', '"comic strips"', '"graphic novel"', '"graphic novels"', '"marvel comics"',
  '"dc comics"', '"archie comics"', '"british comics"', '"superhero comics"', '"underground comics"',
  '"horror comics"', '"golden age comics"', '"golden age comic books"', '"hindi comics"',
  '"manoj comics"', '"christian comics"', '"spire christian comic"', '"alternative comics"',
  '"alternative comic"', 'manga_library', '"manga book"', '"how to draw manga"', 'comics_inbox',
  'comicgenesis', '"sprite comic"', '"1990s comics"', '"sonic the comic"', '"whiz comics"',
  '"wow comics"', '"comics wow"', '"comics whiz"', '"bessy comic"', '"cizgi roman comic"',
  '"comics & graphic novels"', '"comic books and graphic novels"', '"comic books, strips, etc."',
  '"comic europeo"', '"hanna-barbera comics"', '"wizard: the guide to comics"', '"cómic terror"',
  '"cómic galaxia bramford"', '"exciting comics"', '"pony comics"', 'magazine',
  '"advertising art"', '"graphic arts"',
];

final String folkscanomyComicsQuery =
    '(collection:folkscanomy*) AND mediatype:texts AND subject:(${folkscanomyComicSubjects.join(' OR ')})';

const ArchiveCollection allArchiveTexts = ArchiveCollection(id: 'all-texts', name: 'All texts', query: 'mediatype:texts');

List<ArchiveCollection> archiveCollections() => [
      const ArchiveCollection(id: 'folkscanomy', name: 'folkscanomy — everything', query: 'collection:folkscanomy*'),
      ArchiveCollection(id: 'folk-comics', name: 'folkscanomy — comics & manga', query: folkscanomyComicsQuery),
      const ArchiveCollection(id: 'folk-sf', name: 'folkscanomy — sci-fi & fantasy', query: 'collection:folkscanomy_sf'),
      const ArchiveCollection(id: 'folk-fiction', name: 'folkscanomy — fiction', query: 'collection:folkscanomy_fiction'),
      const ArchiveCollection(id: 'folk-computer', name: 'folkscanomy — computers', query: 'collection:folkscanomy_computer'),
      const ArchiveCollection(id: 'folk-science', name: 'folkscanomy — science', query: 'collection:folkscanomy_science'),
      const ArchiveCollection(id: 'folk-history', name: 'folkscanomy — history', query: 'collection:folkscanomy_history'),
      const ArchiveCollection(id: 'folk-gameart', name: 'folkscanomy — game art books', query: 'collection:folkscanomy_gameartbooks'),
    ];

String? bookIsbn(String query) {
  final isbn = query.replaceFirst(RegExp(r'^isbn(?:-1[03])?:?\s*', caseSensitive: false), '').replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  return RegExp(r'^(?:\d{9}[\dX]|97[89]\d{10})$').hasMatch(isbn) ? isbn : null;
}

/// Port of archiveService.ts's BooksService: Open Library + archive.org search
/// and item files, without the native WebView reader (EPUB/PDF are opened by
/// the Flutter readers or the browser).
class ArchiveService {
  ArchiveService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, List<ArchiveBook>> _searchCache = {};
  final Map<String, List<ArchiveBookFile>> _filesCache = {};

  static const _textFormat = r'\.(pdf|epub|cbz|cbr|djvu|txt|mobi|azw3?)$';

  Future<dynamic> _getJson(String url, {int timeoutSeconds = 15}) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url), headers: const {'Accept': 'application/json'}).timeout(Duration(seconds: timeoutSeconds));
    } catch (_) {
      throw const ArchiveException('Could not reach the Internet Archive.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ArchiveException('The archive answered HTTP ${response.statusCode}.');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const ArchiveException('The archive returned unreadable data.');
    }
  }

  static String? _firstOf(dynamic value) {
    if (value is List) return value.isEmpty ? null : '${value.first}';
    if (value == null) return null;
    return '$value';
  }

  /// Open Library search; items with an archive.org copy come first.
  Future<List<ArchiveBook>> searchOpenLibrary(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final cacheKey = 'ol:$trimmed:$page';
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;
    final isbn = bookIsbn(trimmed);
    final url = 'https://openlibrary.org/search.json?${isbn != null ? 'isbn' : 'q'}='
        '${Uri.encodeQueryComponent(isbn ?? trimmed)}&limit=24&page=$page'
        '&fields=key,title,author_name,first_publish_year,cover_i,ia,ebook_access'
        '${isbn != null ? ',editions,editions.key,editions.ia,editions.ebook_access' : ''}';
    final data = await _getJson(url, timeoutSeconds: 12);
    if (data is! Map || data['docs'] is! List) throw const ArchiveException('Open Library search did not answer.');
    final items = <ArchiveBook>[];
    for (final entry in data['docs'] as List) {
      if (entry is! Map) continue;
      final doc = Map<String, dynamic>.from(entry);
      final iaList = doc['ia'] is List ? (doc['ia'] as List).whereType<String>().toList() : const <String>[];
      Map<String, dynamic>? edition;
      if (isbn != null && doc['editions'] is Map) {
        final docs = doc['editions']['docs'];
        if (docs is List && docs.isNotEmpty && docs.first is Map) {
          edition = Map<String, dynamic>.from(docs.first);
        }
      }
      final editionIa = edition?['ia'] is List && (edition!['ia'] as List).isNotEmpty ? '${edition['ia'][0]}' : null;
      final identifier = editionIa ?? (iaList.isNotEmpty ? iaList.first : null);
      final access = edition != null ? edition['ebook_access'] : doc['ebook_access'];
      final cover = doc['cover_i'] != null ? 'https://covers.openlibrary.org/b/id/${doc['cover_i']}-L.jpg' : null;
      final title = '${doc['title'] ?? 'Untitled'}';
      items.add(ArchiveBook(
        id: '${doc['key'] ?? identifier ?? title}',
        title: title,
        authors: (doc['author_name'] as List?)?.whereType<String>().take(3).toList() ?? const [],
        year: doc['first_publish_year'] != null ? '${doc['first_publish_year']}' : null,
        coverUrl: cover ?? (identifier != null ? 'https://archive.org/services/img/$identifier' : null),
        identifier: identifier,
        openLibraryKey: edition?['key']?.toString() ?? '${doc['key'] ?? ''}',
        source: 'openlibrary',
        note: identifier != null ? 'Full text on archive.org' : null,
        restricted: access == 'borrowable' || access == 'printdisabled',
      ));
    }
    items.sort((a, b) => (b.identifier != null ? 1 : 0) - (a.identifier != null ? 1 : 0));
    _cacheSearch(cacheKey, items);
    return items;
  }

  /// archive.org search, scoped to a collection query.
  Future<List<ArchiveBook>> searchArchive(String query, ArchiveCollection collection, {int page = 1, int rows = 24}) async {
    final trimmed = query.trim();
    final cacheKey = 'ia:${collection.id}:${collection.query}:$trimmed:$page:$rows';
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;
    final isbn = bookIsbn(trimmed);
    final words = trimmed.isEmpty ? '' : trimmed.split(RegExp(r'\s+')).map((word) => jsonEncode(word)).join(' AND ');
    final terms = isbn != null ? 'isbn:"$isbn"' : '(title:($words) OR creator:($words))';
    final q = '(${collection.query}) AND mediatype:texts${trimmed.isEmpty ? '' : ' AND $terms'}';
    final url = 'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent(q)}'
        '&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&fl%5B%5D=year&fl%5B%5D=language&fl%5B%5D=access-restricted-item'
        '&rows=$rows&page=$page&output=json';
    final data = await _getJson(url);
    final docs = data is Map && data['response'] is Map ? data['response']['docs'] : null;
    if (docs is! List) throw const ArchiveException('Internet Archive search did not answer.');
    final items = <ArchiveBook>[];
    for (final entry in docs) {
      if (entry is! Map) continue;
      final doc = Map<String, dynamic>.from(entry);
      final identifier = '${doc['identifier'] ?? ''}';
      if (identifier.isEmpty) continue;
      final creators = doc['creator'] is List
          ? (doc['creator'] as List).take(3).map((e) => '$e').toList()
          : doc['creator'] != null
              ? ['${doc['creator']}']
              : const <String>[];
      final restricted = doc['access-restricted-item'] == true || doc['access-restricted-item'] == 'true';
      items.add(ArchiveBook(
        id: 'archive:$identifier',
        title: _firstOf(doc['title']) ?? identifier,
        authors: creators,
        year: _firstOf(doc['year']),
        coverUrl: 'https://archive.org/services/img/$identifier',
        identifier: identifier,
        source: 'archive',
        restricted: restricted,
      ));
    }
    items.sort((a, b) => (a.restricted ? 1 : 0) - (b.restricted ? 1 : 0));
    _cacheSearch(cacheKey, items);
    return items;
  }

  void _cacheSearch(String key, List<ArchiveBook> items) {
    if (_searchCache.length >= 24) _searchCache.remove(_searchCache.keys.first);
    _searchCache[key] = items;
  }

  /// Downloadable text files inside an archive.org item (pdf/epub/cbz/...).
  Future<List<ArchiveBookFile>> itemFiles(String identifier) async {
    final cached = _filesCache[identifier];
    if (cached != null) return cached;
    final data = await _getJson('https://archive.org/metadata/${Uri.encodeComponent(identifier)}', timeoutSeconds: 12);
    final files = <ArchiveBookFile>[];
    if (data is Map && data['files'] is List) {
      for (final entry in data['files'] as List) {
        if (entry is! Map) continue;
        final name = '${entry['name'] ?? ''}';
        if (name.isEmpty || entry['private'] == true || entry['private'] == 'true') continue;
        if (!RegExp(_textFormat, caseSensitive: false).hasMatch(name)) continue;
        files.add(ArchiveBookFile(
          name: name,
          format: (name.split('.').last).toUpperCase(),
          url: 'https://archive.org/download/${Uri.encodeComponent(identifier)}/${Uri.encodeComponent(name)}',
          sizeBytes: int.tryParse('${entry['size'] ?? ''}'),
        ));
      }
    }
    if (_filesCache.length >= 40) _filesCache.remove(_filesCache.keys.first);
    _filesCache[identifier] = files;
    return files;
  }

  static String detailsUrl(String identifier) => 'https://archive.org/details/${Uri.encodeComponent(identifier)}';

  static String leafImageUrl(String identifier, int leaf, {int width = 760}) =>
      'https://archive.org/download/${Uri.encodeComponent(identifier)}/page/n${leaf}_w$width.jpg';

  static String workUrl(String key) => 'https://openlibrary.org${key.startsWith('/') ? key : '/$key'}';

  static String formatSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    if (bytes > 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / 1024).round()} KB';
  }

  void dispose() => _http.close();
}
