import 'engine_host.dart';

/// One title from the Sanka/Comick/Kotatsu comic & manga catalogues.
class ReadingTitle {
  final String id;
  final String slug;
  final String? detailPath;
  final String title;
  final String? poster;
  final String? summary;
  final String? year;
  final String? status;
  final String? chapter;
  final String? rating;
  final String? comicType;
  final List<String> genres;
  final String kind;
  final String source;
  final String? sourceUrl;
  final List<String> languages;

  const ReadingTitle({
    required this.id,
    required this.slug,
    this.detailPath,
    required this.title,
    this.poster,
    this.summary,
    this.year,
    this.status,
    this.chapter,
    this.rating,
    this.comicType,
    this.genres = const [],
    this.kind = 'comic',
    this.source = '',
    this.sourceUrl,
    this.languages = const [],
  });

  static ReadingTitle? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final title = (json['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) return null;
    return ReadingTitle(
      id: id,
      slug: (json['slug'] ?? id).toString(),
      detailPath: json['detailPath'] as String?,
      title: title,
      poster: json['poster'] as String?,
      summary: json['summary'] as String?,
      year: json['year']?.toString(),
      status: json['status'] as String?,
      chapter: json['chapter']?.toString(),
      rating: json['rating']?.toString(),
      comicType: json['comicType'] as String?,
      genres: (json['genres'] as List?)?.whereType<String>().toList() ?? const [],
      kind: (json['kind'] ?? 'comic').toString(),
      source: (json['source'] ?? '').toString(),
      sourceUrl: json['sourceUrl'] as String?,
      languages: (json['languages'] as List?)?.whereType<String>().toList() ?? const [],
    );
  }
}

class ReadingTitlesPage {
  final List<ReadingTitle> items;
  final bool hasMore;
  final int page;

  const ReadingTitlesPage({this.items = const [], this.hasMore = false, this.page = 1});
}

class ReadingChapter {
  final String id;
  final String slug;
  final String? chapterPath;
  final String title;
  final String? date;
  final String? language;

  const ReadingChapter({
    required this.id,
    required this.slug,
    this.chapterPath,
    required this.title,
    this.date,
    this.language,
  });

  /// The JSON shape the Kotatsu/Webtoons engines expect back.
  Map<String, dynamic> toEngineJson() => {
        'id': id,
        'url': chapterPath ?? slug,
        'name': title,
        'chapterNumber': double.tryParse(RegExp(r'[\d.]+').firstMatch(title)?.group(0) ?? ''),
      };
}

class ReadingDetail {
  final String title;
  final String? poster;
  final String? summary;
  final String? status;
  final String? author;
  final String? rating;
  final String? comicType;
  final List<String> genres;
  final List<ReadingChapter> chapters;
  final int? nextChapterPage;

  const ReadingDetail({
    this.title = '',
    this.poster,
    this.summary,
    this.status,
    this.author,
    this.rating,
    this.comicType,
    this.genres = const [],
    this.chapters = const [],
    this.nextChapterPage,
  });
}

class ReadingSourceInfo {
  final String id;
  final String label;

  const ReadingSourceInfo(this.id, this.label);
}

/// The extra comic/manga sources bundled from the React app: Sanka Comic
/// (BacaKomik, Komikindo, Shinigami, Kiryuu), Comick, WEBTOON, WeebCentral,
/// Twokinds, Pepper&Carrot, MangaDex and the Kotatsu providers (MangaKatana,
/// MangaTellers, Guya Cubari).
class ReadingEngines {
  ReadingEngines._();

  static List<ReadingSourceInfo>? _sourcesCache;

  static Future<List<ReadingSourceInfo>> comicSources() async {
    final cached = _sourcesCache;
    if (cached != null) return cached;
    final raw = await EngineHost.instance.run<Map<Object?, Object?>>('sankaSources', const []);
    final out = <ReadingSourceInfo>[];
    final list = raw['comic'];
    if (list is List) {
      for (final entry in list) {
        if (entry is Map && entry['id'] != null) {
          out.add(ReadingSourceInfo('${entry['id']}', '${entry['label'] ?? entry['id']}'));
        }
      }
    }
    // Sources the engine dispatches directly (see sankaService fetch functions).
    const extras = [
      ReadingSourceInfo('comick', 'Comick'),
      ReadingSourceInfo('webtoon', 'WEBTOON'),
      ReadingSourceInfo('weebcentral', 'Weeb Central'),
      ReadingSourceInfo('mangadex', 'MangaDex'),
      ReadingSourceInfo('twokinds', 'Twokinds'),
      ReadingSourceInfo('peppercarrot', 'Pepper&Carrot'),
      ReadingSourceInfo('mangakatana', 'MangaKatana'),
      ReadingSourceInfo('mangatellers', 'MangaTellers'),
      ReadingSourceInfo('guyacubari', 'Guya Cubari'),
    ];
    for (final extra in extras) {
      if (!out.any((source) => source.id == extra.id)) out.add(extra);
    }
    _sourcesCache = out;
    return out;
  }

  static Future<ReadingTitlesPage> titles({
    String kind = 'comic',
    String source = 'bacakomik',
    String query = '',
    String feed = 'latest',
    int page = 1,
    String language = 'all',
    String? subSource,
  }) async {
    final raw = await EngineHost.instance.run<Object?>('sankaTitles', [
      {
        'kind': kind,
        'source': source,
        'query': query,
        'feed': feed,
        'page': page,
        'language': language,
        'subSource': ?subSource,
      }
    ]);
    if (raw is! Map) return ReadingTitlesPage(page: page);
    final items = <ReadingTitle>[];
    if (raw['items'] is List) {
      for (final entry in raw['items'] as List) {
        if (entry is Map) {
          final parsed = ReadingTitle.tryFromJson(Map<String, dynamic>.from(entry));
          if (parsed != null) items.add(parsed);
        }
      }
    }
    return ReadingTitlesPage(
      items: items,
      hasMore: raw['hasMore'] == true,
      page: (raw['page'] as num?)?.toInt() ?? page,
    );
  }

  static Future<ReadingDetail> detail({
    required String source,
    required String slug,
    String? detailPath,
    String language = 'all',
    int page = 1,
  }) async {
    final raw = await EngineHost.instance.run<Object?>('sankaDetail', [
      {
        'source': source,
        'slug': slug,
        'detailPath': ?detailPath,
        'language': language,
        'page': page,
      }
    ]);
    if (raw is! Map) return const ReadingDetail();
    final chapters = <ReadingChapter>[];
    if (raw['chapters'] is List) {
      for (final entry in raw['chapters'] as List) {
        if (entry is! Map) continue;
        final id = (entry['id'] ?? '').toString();
        if (id.isEmpty) continue;
        chapters.add(ReadingChapter(
          id: id,
          slug: (entry['slug'] ?? id).toString(),
          chapterPath: entry['chapterPath'] as String?,
          title: (entry['title'] ?? 'Chapter').toString(),
          date: entry['date'] as String?,
          language: entry['language'] as String?,
        ));
      }
    }
    return ReadingDetail(
      title: (raw['title'] ?? '').toString(),
      poster: raw['poster'] as String?,
      summary: raw['summary'] as String?,
      status: raw['status'] as String?,
      author: raw['author'] as String?,
      rating: raw['rating']?.toString(),
      comicType: raw['comicType'] as String?,
      genres: (raw['genres'] as List?)?.whereType<String>().toList() ?? const [],
      chapters: chapters,
      nextChapterPage: (raw['nextChapterPage'] as num?)?.toInt(),
    );
  }

  static Future<List<String>> pages({
    required String source,
    required String slug,
    String? chapterPath,
    String language = 'all',
  }) async {
    final raw = await EngineHost.instance.run<Object?>('sankaPages', [
      {
        'source': source,
        'slug': slug,
        'chapterPath': ?chapterPath,
        'language': language,
      }
    ]);
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((url) => url.startsWith('http')).toList();
  }

  // ── Extra manga sources (WeebCentral / WEBTOON / Kotatsu providers) ─────

  static Future<List<ReadingTitle>> weebcentralCatalog(String query, int page) async {
    final raw = await EngineHost.instance.run<Object?>('weebcentralCatalog', [query, page]);
    return _mapWeebcentral(raw);
  }

  static Future<Map<String, dynamic>> weebcentralDetail(String seriesId) async {
    final raw = await EngineHost.instance.run<Object?>('weebcentralDetail', [seriesId]);
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  static List<ReadingTitle> _mapWeebcentral(Object? raw) {
    if (raw is! List) return const [];
    final out = <ReadingTitle>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = '${entry['id'] ?? ''}';
      final title = '${entry['title'] ?? ''}'.trim();
      if (id.isEmpty || title.isEmpty) continue;
      out.add(ReadingTitle(
        id: 'weebcentral:$id',
        slug: id,
        detailPath: '/series/$id',
        title: title,
        poster: (entry['coverNormal'] ?? entry['coverSmall'] ?? '').toString(),
        comicType: entry['type'] as String?,
        genres: (entry['tags'] as List?)?.whereType<String>().toList() ?? const [],
        source: 'weebcentral',
        sourceUrl: 'https://weebcentral.com/series/$id',
        kind: 'manga',
      ));
    }
    return out;
  }

  static Future<List<ReadingChapter>> weebcentralChapters(String seriesId) async {
    final raw = await EngineHost.instance.run<Object?>('weebcentralChapters', [seriesId]);
    if (raw is! List) return const [];
    final out = <ReadingChapter>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = '${entry['id'] ?? ''}';
      if (id.isEmpty) continue;
      out.add(ReadingChapter(id: id, slug: id, chapterPath: id, title: '${entry['name'] ?? 'Chapter'}'));
    }
    return out;
  }

  static Future<List<String>> weebcentralPages(String chapterId) async {
    final raw = await EngineHost.instance.run<Object?>('weebcentralPages', [chapterId]);
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((url) => url.startsWith('http')).toList();
  }

  static Future<ReadingTitlesPage> webtoonsCatalog(String query, int page) async {
    final raw = await EngineHost.instance.run<Object?>('webtoonsCatalog', [query, page]);
    return _mapCatalogPage(raw, 'webtoons');
  }

  static Future<List<ReadingChapter>> webtoonsChapters(Map<String, dynamic> item, int page) async {
    final raw = await EngineHost.instance.run<Object?>('webtoonsChapters', [item, page]);
    if (raw is! Map || raw['chapters'] is! List) return const [];
    final out = <ReadingChapter>[];
    for (final entry in raw['chapters'] as List) {
      if (entry is! Map) continue;
      out.add(ReadingChapter(
        id: '${entry['id']}',
        slug: '${entry['url']}',
        chapterPath: '${entry['url']}',
        title: '${entry['name']}',
      ));
    }
    return out;
  }

  static Future<List<String>> webtoonsPages(Map<String, dynamic> chapter) async {
    final raw = await EngineHost.instance.run<Object?>('webtoonsPages', [chapter]);
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((url) => url.startsWith('http')).toList();
  }

  static Future<ReadingTitlesPage> kotatsuCatalog(String provider, String query, int page) async {
    final raw = await EngineHost.instance.run<Object?>('kotatsuCatalog', [provider, query, page]);
    return _mapCatalogPage(raw, provider);
  }

  static Future<List<ReadingChapter>> kotatsuChapters(String provider, Map<String, dynamic> item) async {
    final raw = await EngineHost.instance.run<Object?>('kotatsuChapters', [provider, item]);
    if (raw is! List) return const [];
    final out = <ReadingChapter>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      out.add(ReadingChapter(
        id: '${entry['id']}',
        slug: '${entry['url'] ?? entry['id']}',
        chapterPath: '${entry['url'] ?? entry['id']}',
        title: '${entry['name'] ?? 'Chapter'}',
      ));
    }
    return out;
  }

  static Future<List<String>> kotatsuPages(String provider, Map<String, dynamic> chapter) async {
    final raw = await EngineHost.instance.run<Object?>('kotatsuPages', [provider, chapter]);
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((url) => url.startsWith('http')).toList();
  }

  static ReadingTitlesPage _mapCatalogPage(Object? raw, String source) {
    if (raw is! Map) return const ReadingTitlesPage();
    final items = <ReadingTitle>[];
    if (raw['items'] is List) {
      for (final entry in raw['items'] as List) {
        if (entry is! Map) continue;
        final id = '${entry['id'] ?? ''}';
        final title = '${entry['title'] ?? ''}'.trim();
        if (id.isEmpty || title.isEmpty) continue;
        items.add(ReadingTitle(
          id: id,
          slug: '${entry['id'] ?? ''}',
          title: title,
          poster: entry['coverNormal'] as String? ?? entry['coverSmall'] as String?,
          comicType: entry['type'] as String?,
          source: source,
          sourceUrl: entry['url'] as String?,
          kind: 'manga',
        ));
      }
    }
    return ReadingTitlesPage(
      items: items,
      hasMore: raw['hasMore'] == true,
      page: (raw['page'] as num?)?.toInt() ?? 1,
    );
  }
}
