import '../models/media_item.dart';
import 'engine_host.dart';

/// One Book tab publication site (Anna's Archive, WeLib, Z-Library…).
class BookSite {
  final String id;
  final String label;
  final String origin;
  final bool browser;
  final bool download;
  const BookSite({
    required this.id,
    required this.label,
    required this.origin,
    this.browser = false,
    this.download = false,
  });
}

class BookSiteTitle {
  final String id;
  final String slug;
  final String title;
  final String? poster;
  final String? summary;
  final String? sourceUrl;
  const BookSiteTitle({
    required this.id,
    required this.slug,
    required this.title,
    this.poster,
    this.summary,
    this.sourceUrl,
  });

  static BookSiteTitle? tryFromJson(Map<String, dynamic> json) {
    final id = '${json['id'] ?? ''}';
    final title = '${json['title'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty) return null;
    return BookSiteTitle(
      id: id,
      slug: '${json['slug'] ?? id}',
      title: title,
      poster: json['poster'] as String?,
      summary: json['summary'] as String?,
      sourceUrl: json['sourceUrl'] as String?,
    );
  }
}

class BookSitePage {
  final List<BookSiteTitle> items;
  final bool hasMore;
  final int page;
  const BookSitePage({this.items = const [], this.hasMore = false, this.page = 1});
}

class BookSiteFile {
  final String name;
  final String format;
  final String url;
  const BookSiteFile({required this.name, required this.format, required this.url});
}

/// One Bookracy catalogue row (a book with a direct md5 download).
class BookracyBook {
  final String id;
  final String title;
  final List<String> authors;
  final String? year;
  final String? coverUrl;
  final String? downloadUrl;
  final String format;
  final String? size;
  const BookracyBook({
    required this.id,
    required this.title,
    this.authors = const [],
    this.year,
    this.coverUrl,
    this.downloadUrl,
    this.format = 'epub',
    this.size,
  });

  String get authorsLabel => authors.isEmpty ? 'Unknown author' : authors.join(', ');

  static BookracyBook? tryFromJson(Map<String, dynamic> json) {
    final id = '${json['id'] ?? ''}';
    final title = '${json['title'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty) return null;
    return BookracyBook(
      id: id,
      title: title,
      authors: (json['authors'] as List?)?.whereType<String>().toList() ?? const [],
      year: json['year']?.toString(),
      coverUrl: json['coverUrl'] as String?,
      downloadUrl: json['downloadUrl'] as String?,
      format: '${json['bookracyFiletype'] ?? 'epub'}',
      size: json['bookracySize']?.toString(),
    );
  }
}

class BookracySection {
  final String label;
  final List<BookracyBook> items;
  const BookracySection(this.label, this.items);
}

class ImdxSettings {
  final bool enabled;
  final String baseUrl;
  final String apiKey;
  const ImdxSettings({this.enabled = false, this.baseUrl = '', this.apiKey = ''});

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        if (baseUrl.trim().isNotEmpty) 'baseUrl': baseUrl.trim(),
        if (apiKey.trim().isNotEmpty) 'apiKey': apiKey.trim(),
      };
}

class ReadingCatalogSource {
  final String name;
  final bool adult;
  const ReadingCatalogSource(this.name, this.adult);
}

/// The extras the Books tab, Discover and Settings ask the engine for: the
/// publication sites, Bookracy, IMDx metadata and the reading source indexes.
class BooksExtraService {
  BooksExtraService._();

  // ── Publication sites ────────────────────────────────────────────────────

  static Future<Map<String, BookSite>> sites() async {
    final raw = await EngineHost.instance.run<Object?>('bookSites', const []);
    final out = <String, BookSite>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is! Map) return;
        final id = '$key';
        out[id] = BookSite(
          id: id,
          label: '${value['label'] ?? id}',
          origin: '${value['origin'] ?? ''}',
          browser: value['browser'] == true,
          download: value['download'] == true,
        );
      });
    }
    return out;
  }

  static Future<String> siteUrl(
    String source,
    String query, {
    String language = 'all',
    int page = 1,
    bool books = false,
  }) async {
    final raw = await EngineHost.instance.run<Object?>('bookSiteUrl', [source, query, language, page, books]);
    return '${raw ?? ''}';
  }

  static Future<BookSitePage> search(
    String source,
    String query, {
    String language = 'all',
    int page = 1,
    bool books = false,
  }) async {
    final raw = await EngineHost.instance.run<Object?>(
      'bookSiteSearch',
      [source, query, language, page, books],
      timeout: const Duration(seconds: 40),
    );
    if (raw is! Map) return BookSitePage(page: page);
    final items = <BookSiteTitle>[];
    if (raw['items'] is List) {
      for (final entry in raw['items'] as List) {
        if (entry is Map) {
          final parsed = BookSiteTitle.tryFromJson(Map<String, dynamic>.from(entry));
          if (parsed != null) items.add(parsed);
        }
      }
    }
    return BookSitePage(items: items, hasMore: raw['hasMore'] == true, page: page);
  }

  static Future<List<BookSiteFile>> files(String source, String url) async {
    final raw = await EngineHost.instance.run<Object?>(
      'bookSiteFiles',
      [source, url],
      timeout: const Duration(seconds: 40),
    );
    final out = <BookSiteFile>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final fileUrl = '${entry['url'] ?? ''}';
        if (fileUrl.isEmpty) continue;
        out.add(BookSiteFile(
          name: '${entry['name'] ?? 'File'}',
          format: '${entry['format'] ?? 'File'}',
          url: fileUrl,
        ));
      }
    }
    return out;
  }

  // ── Bookracy ─────────────────────────────────────────────────────────────

  static Future<List<BookracyBook>> bookracySearch(String query, {int page = 1, int limit = 24, String lang = 'en'}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'bookracySearch',
      [query, page, limit, lang],
      timeout: const Duration(seconds: 30),
    );
    final out = <BookracyBook>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          final parsed = BookracyBook.tryFromJson(Map<String, dynamic>.from(entry));
          if (parsed != null) out.add(parsed);
        }
      }
    }
    return out;
  }

  static Future<List<BookracySection>> bookracyFeatured({String lang = 'en'}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'bookracyFeatured',
      [lang],
      timeout: const Duration(seconds: 60),
    );
    final out = <BookracySection>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final items = <BookracyBook>[];
        if (entry['items'] is List) {
          for (final row in entry['items'] as List) {
            if (row is Map) {
              final parsed = BookracyBook.tryFromJson(Map<String, dynamic>.from(row));
              if (parsed != null) items.add(parsed);
            }
          }
        }
        if (items.isNotEmpty) out.add(BookracySection('${entry['label'] ?? 'Books'}', items));
      }
    }
    return out;
  }

  // ── IMDx metadata ────────────────────────────────────────────────────────

  static MediaItem? _media(Object? raw) {
    if (raw is Map) return MediaItem.tryFromEngine(Map<String, dynamic>.from(raw));
    return null;
  }

  static List<MediaItem> _mediaList(Object? raw) {
    final out = <MediaItem>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          final item = MediaItem.tryFromEngine(Map<String, dynamic>.from(entry));
          if (item != null) out.add(item);
        }
      }
    }
    return out;
  }

  static Future<bool> imdxVerify(ImdxSettings settings) async {
    try {
      await EngineHost.instance.run<Object?>('imdxVerify', [settings.toJson()], timeout: const Duration(seconds: 25));
      return true;
    } catch (error) {
      throw ImdxException(_cleanError(error));
    }
  }

  static Future<List<MediaItem>> imdxSearch(String query, ImdxSettings settings) async {
    try {
      final raw = await EngineHost.instance.run<Object?>(
        'imdxSearch',
        [query, settings.toJson()],
        timeout: const Duration(seconds: 25),
      );
      return _mediaList(raw);
    } catch (error) {
      throw ImdxException(_cleanError(error));
    }
  }

  static Future<List<MediaItem>> imdxList(
    ImdxSettings settings, {
    List<String> types = const ['MOVIE', 'TV_SERIES'],
    String sortBy = 'SORT_BY_POPULARITY',
  }) async {
    try {
      final raw = await EngineHost.instance.run<Object?>(
        'imdxList',
        [settings.toJson(), types, sortBy],
        timeout: const Duration(seconds: 25),
      );
      return _mediaList(raw);
    } catch (error) {
      throw ImdxException(_cleanError(error));
    }
  }

  static Future<MediaItem> imdxEnrich(MediaItem media, ImdxSettings settings) async {
    try {
      final raw = await EngineHost.instance.run<Object?>(
        'imdxEnrich',
        [media.toEngineJson(), settings.toJson()],
        timeout: const Duration(seconds: 30),
      );
      final enriched = _media(raw);
      return enriched ?? media;
    } catch (_) {
      return media;
    }
  }

  static String _cleanError(Object error) =>
      error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');

  // ── Reading source directories ───────────────────────────────────────────

  static Future<List<ReadingCatalogSource>> readingCatalog(String repository) async {
    try {
      final raw = await EngineHost.instance.run<Object?>(
        'readingCatalog',
        [repository],
        timeout: const Duration(seconds: 30),
      );
      final out = <ReadingCatalogSource>[];
      if (raw is List) {
        for (final entry in raw) {
          if (entry is! Map) continue;
          final name = '${entry['name'] ?? ''}'.trim();
          if (name.isEmpty) continue;
          out.add(ReadingCatalogSource(name, entry['adult'] == true));
        }
      }
      return out;
    } catch (_) {
      throw const FormatException('Could not load sources.');
    }
  }
}

class ImdxException implements Exception {
  final String message;
  const ImdxException(this.message);
  @override
  String toString() => message;
}
