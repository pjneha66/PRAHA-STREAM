import 'engine_host.dart';

class BuiltinNovelInfo {
  final String id;
  final String label;
  final String origin;
  const BuiltinNovelInfo({required this.id, required this.label, required this.origin});
}

class BuiltinNovel {
  final String title;
  final String url;
  final String source;
  final String? cover;
  final String? author;
  const BuiltinNovel({required this.title, required this.url, required this.source, this.cover, this.author});

  Map<String, dynamic> toJson() => {
        'title': title,
        'url': url,
        'source': source,
        if (cover != null) 'cover': cover,
        if (author != null) 'author': author,
      };

  static BuiltinNovel? tryFromJson(Map<String, dynamic> json) {
    final title = '${json['title'] ?? ''}'.trim();
    final url = '${json['url'] ?? ''}'.trim();
    final source = '${json['source'] ?? ''}'.trim();
    if (title.isEmpty || url.isEmpty || source.isEmpty) return null;
    return BuiltinNovel(title: title, url: url, source: source, cover: json['cover'] as String?, author: json['author'] as String?);
  }
}

class BuiltinNovelChapter {
  final String title;
  final String url;
  final String source;
  const BuiltinNovelChapter({required this.title, required this.url, required this.source});

  Map<String, dynamic> toJson() => {'title': title, 'url': url, 'source': source};

  static BuiltinNovelChapter? tryFromJson(Map<String, dynamic> json) {
    final title = '${json['title'] ?? ''}'.trim();
    final url = '${json['url'] ?? ''}'.trim();
    final source = '${json['source'] ?? ''}'.trim();
    if (title.isEmpty || url.isEmpty || source.isEmpty) return null;
    return BuiltinNovelChapter(title: title, url: url, source: source);
  }
}

class BuiltinNovelPage {
  final List<BuiltinNovel> items;
  final bool hasMore;
  const BuiltinNovelPage({this.items = const [], this.hasMore = false});
}

class BuiltinChapterPage {
  final List<BuiltinNovelChapter> items;
  final int pageCount;
  const BuiltinChapterPage({this.items = const [], this.pageCount = 1});
}

/// The built-in novel readers beside LNReader plugins: ReadNovelFull, The
/// Wandering Inn, Standard Ebooks and Novgo, through the bundled engine.
class NovelBuiltinService {
  NovelBuiltinService._();

  static Future<Map<String, BuiltinNovelInfo>> sources() async {
    final raw = await EngineHost.instance.run<Object?>('novelBuiltins', const []);
    final out = <String, BuiltinNovelInfo>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is! Map) return;
        out['$key'] = BuiltinNovelInfo(id: '$key', label: '${value['label'] ?? key}', origin: '${value['origin'] ?? ''}');
      });
    }
    return out;
  }

  static Future<BuiltinNovelPage> search(String source, String query, int page) async {
    final raw = await EngineHost.instance.run<Object?>(
      'novelBuiltinSearch',
      [source, query, page],
      timeout: const Duration(seconds: 40),
    );
    final items = <BuiltinNovel>[];
    var hasMore = false;
    if (raw is Map) {
      hasMore = raw['hasMore'] == true;
      if (raw['items'] is List) {
        for (final entry in raw['items'] as List) {
          if (entry is Map) {
            final parsed = BuiltinNovel.tryFromJson(Map<String, dynamic>.from(entry));
            if (parsed != null) items.add(parsed);
          }
        }
      }
    }
    return BuiltinNovelPage(items: items, hasMore: hasMore);
  }

  static Future<BuiltinChapterPage> chapters(BuiltinNovel novel, int page) async {
    final raw = await EngineHost.instance.run<Object?>(
      'novelBuiltinChapters',
      [novel.toJson(), page],
      timeout: const Duration(seconds: 45),
    );
    final items = <BuiltinNovelChapter>[];
    var pageCount = 1;
    if (raw is Map) {
      pageCount = (raw['pageCount'] as num?)?.toInt() ?? 1;
      if (raw['items'] is List) {
        for (final entry in raw['items'] as List) {
          if (entry is Map) {
            final parsed = BuiltinNovelChapter.tryFromJson(Map<String, dynamic>.from(entry));
            if (parsed != null) items.add(parsed);
          }
        }
      }
    }
    return BuiltinChapterPage(items: items, pageCount: pageCount < 1 ? 1 : pageCount);
  }

  static Future<List<String>> text(BuiltinNovelChapter chapter) async {
    final raw = await EngineHost.instance.run<Object?>(
      'novelBuiltinText',
      [chapter.toJson()],
      timeout: const Duration(seconds: 45),
    );
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((line) => line.trim().isNotEmpty).toList();
  }
}
