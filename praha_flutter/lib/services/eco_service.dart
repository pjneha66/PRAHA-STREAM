import '../models/addon.dart';
import '../models/media_item.dart';
import 'engine_host.dart';

/// One installed extension ecosystem entry (Sora, SkyStream, Zangetsu, AnymeX).
class EcoExtension {
  final Map<String, dynamic> raw;
  const EcoExtension(this.raw);

  String get key => '${raw['key'] ?? ''}';
  String get ecosystem => '${raw['ecosystem'] ?? ''}';
  String get id => '${raw['id'] ?? ''}';
  String get name => '${raw['name'] ?? id}';
  String get url => '${raw['url'] ?? ''}';
  String get version => '${raw['version'] ?? ''}';
  String get lang => '${raw['lang'] ?? 'en'}';
  String get kind => '${raw['kind'] ?? 'series'}';
  String? get logo => raw['logo'] as String?;
  String? get baseUrl => raw['baseUrl'] as String?;
  String? get sourceUrl => raw['sourceUrl'] as String?;
  bool get nsfw => raw['nsfw'] == true;
  bool get enabled => raw['enabled'] != false;

  String get ecosystemLabel {
    switch (ecosystem) {
      case 'sora':
        return 'Sora';
      case 'skystream':
        return 'SkyStream';
      case 'zangetsu':
        return 'Zangetsu';
      case 'anymex':
        return 'AnymeX';
      default:
        return ecosystem;
    }
  }
}

class EcoRepoInfo {
  final String url;
  final String name;
  final String description;
  const EcoRepoInfo({required this.url, required this.name, required this.description});

  static EcoRepoInfo? tryFromJson(Map<String, dynamic> json) {
    final url = '${json['url'] ?? ''}'.trim();
    if (url.isEmpty) return null;
    return EcoRepoInfo(url: url, name: '${json['name'] ?? url}', description: '${json['description'] ?? ''}');
  }
}

class EcoListing {
  final String key;
  final String name;
  final String description;
  final Map<String, dynamic> entry;
  const EcoListing({required this.key, required this.name, required this.description, required this.entry});
}

class EcoRepoListing {
  final String ecosystem;
  final List<EcoListing> listings;
  const EcoRepoListing({required this.ecosystem, this.listings = const []});
}

class EcoRow {
  final String title;
  final List<MediaItem> items;
  const EcoRow(this.title, this.items);
}

class EcoInstallResult {
  final bool ok;
  final String? error;
  const EcoInstallResult({required this.ok, this.error});
}

class EcoSettingField {
  final String key;
  final String title;
  final String summary;
  final String type;
  final List<String> entries;
  final List<String> entryValues;
  final Object? value;
  const EcoSettingField({
    required this.key,
    required this.title,
    this.summary = '',
    this.type = 'edit_text',
    this.entries = const [],
    this.entryValues = const [],
    this.value,
  });

  static EcoSettingField? tryFromJson(Map<String, dynamic> json) {
    final key = '${json['key'] ?? ''}';
    if (key.isEmpty) return null;
    final entries = (json['entries'] as List?)?.map((entry) => '$entry').toList() ?? const <String>[];
    final values = (json['entryValues'] as List?)?.map((entry) => '$entry').toList() ?? const <String>[];
    return EcoSettingField(
      key: key,
      title: '${json['title'] ?? key}',
      summary: '${json['summary'] ?? ''}',
      type: '${json['type'] ?? 'edit_text'}',
      entries: entries,
      entryValues: values,
      value: json['value'],
    );
  }
}

/// The extension ecosystems: their store, repositories, installers and the
/// streams they answer, run by the bundled engine.
class EcoService {
  EcoService._();

  static List<Map<String, dynamic>> _maps(Object? raw) {
    if (raw is! List) return const [];
    return [for (final entry in raw) if (entry is Map) Map<String, dynamic>.from(entry)];
  }

  static Future<Map<String, List<EcoRepoInfo>>> defaults() async {
    final raw = await EngineHost.instance.run<Object?>('ecoDefaults', const []);
    final out = <String, List<EcoRepoInfo>>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is! List) return;
        final list = <EcoRepoInfo>[];
        for (final entry in value) {
          if (entry is Map) {
            final parsed = EcoRepoInfo.tryFromJson(Map<String, dynamic>.from(entry));
            if (parsed != null) list.add(parsed);
          }
        }
        out['$key'] = list;
      });
    }
    return out;
  }

  static Future<List<EcoExtension>> list() async {
    final raw = await EngineHost.instance.run<Object?>('ecoList', const []);
    return _maps(raw).map(EcoExtension.new).toList();
  }

  static Future<void> setEnabled(String key, bool enabled) async {
    await EngineHost.instance.run<Object?>('ecoSetEnabled', [key, enabled]);
  }

  static Future<void> remove(String key) async {
    await EngineHost.instance.run<Object?>('ecoRemove', [key]);
  }

  static Future<EcoRepoListing> loadRepo(String url) async {
    final raw = await EngineHost.instance.run<Object?>('ecoLoadRepo', [url], timeout: const Duration(seconds: 40));
    if (raw is! Map) return const EcoRepoListing(ecosystem: '');
    final listings = <EcoListing>[];
    final rows = raw['listings'];
    if (rows is List) {
      for (final entry in rows) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        listings.add(EcoListing(
          key: '${map['key'] ?? ''}',
          name: '${map['name'] ?? ''}',
          description: '${map['description'] ?? ''}',
          entry: map['entry'] is Map ? Map<String, dynamic>.from(map['entry'] as Map) : map,
        ));
      }
    }
    return EcoRepoListing(ecosystem: '${raw['ecosystem'] ?? ''}', listings: listings);
  }

  static Future<EcoInstallResult> install(String ecosystem, String repoUrl, Map<String, dynamic> entry) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoInstall',
      [ecosystem, repoUrl, entry],
      timeout: const Duration(seconds: 90),
    );
    if (raw is Map) {
      if (raw['ok'] == true) return const EcoInstallResult(ok: true);
      return EcoInstallResult(ok: false, error: '${raw['error'] ?? 'The install failed.'}');
    }
    return const EcoInstallResult(ok: false, error: 'The install failed.');
  }

  static List<MediaItem> _mediaList(Object? raw) {
    final out = <MediaItem>[];
    if (raw is! List) return out;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final item = MediaItem.tryFromEngine(Map<String, dynamic>.from(entry));
      if (item != null) out.add(item);
    }
    return out;
  }

  static Future<List<EcoRow>> browseRows(EcoExtension extension) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoBrowseRows',
      [extension.raw],
      timeout: const Duration(seconds: 90),
    );
    final rows = <EcoRow>[];
    if (raw is! List) return rows;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final title = '${entry['title'] ?? ''}';
      final items = _mediaList(entry['items']);
      if (items.isNotEmpty) rows.add(EcoRow(title, items));
    }
    return rows;
  }

  static Future<List<MediaItem>> search(EcoExtension extension, String query, {int page = 1}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoSearch',
      [extension.raw, query, page],
      timeout: const Duration(seconds: 75),
    );
    return _mediaList(raw);
  }

  static List<StreamSource> _streamsFrom(Object? raw) {
    final out = <StreamSource>[];
    if (raw is! List) return out;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final mapped = StreamSource.tryFromEngineJson(Map<String, dynamic>.from(entry));
      if (mapped != null) out.add(mapped);
    }
    return out;
  }

  static Future<List<StreamSource>> streams(
    EcoExtension extension, {
    required String title,
    String? ownId,
    int? season,
    int? episode,
  }) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoStreams',
      [
        extension.raw,
        {
          'title': title,
          if (ownId != null && ownId.isNotEmpty) 'ownId': ownId,
          'season': ?season,
          'episode': ?episode,
        }
      ],
      timeout: const Duration(seconds: 95),
    );
    return _streamsFrom(raw);
  }

  static Future<List<Map<String, dynamic>>> episodes(EcoExtension extension, String ownId) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoEpisodes',
      [extension.raw, ownId],
      timeout: const Duration(seconds: 80),
    );
    return _maps(raw);
  }

  static Future<MediaItem?> detail(EcoExtension extension, String ownId, Map<String, dynamic>? known) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoDetail',
      [extension.raw, ownId, ?known],
      timeout: const Duration(seconds: 80),
    );
    if (raw is Map) return MediaItem.tryFromEngine(Map<String, dynamic>.from(raw));
    return null;
  }

  static Future<List<EcoSettingField>> settingsSchema(EcoExtension extension) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoSettingsSchema',
      [extension.raw],
      timeout: const Duration(seconds: 60),
    );
    final out = <EcoSettingField>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          final parsed = EcoSettingField.tryFromJson(Map<String, dynamic>.from(entry));
          if (parsed != null) out.add(parsed);
        }
      }
    }
    return out;
  }

  static Future<void> saveSetting(EcoExtension extension, EcoSettingField field, Object? value) async {
    await EngineHost.instance.run<Object?>(
      'ecoSaveSetting',
      [
        extension.raw,
        {
          'key': field.key,
          'title': field.title,
          'summary': field.summary,
          'type': field.type,
          'entries': field.entries,
          'entryValues': field.entryValues,
          'value': field.value,
        },
        value,
      ],
      timeout: const Duration(seconds: 30),
    );
  }

  // ── Reading (manga and novels through the installed extensions) ──────────

  static Future<List<EcoExtension>> readingList(String kind, {String? mode}) async {
    final raw = await EngineHost.instance.run<Object?>('ecoReadingList', [kind, ?mode]);
    return _maps(raw).map(EcoExtension.new).toList();
  }

  static Future<({List<Map<String, dynamic>> items, bool hasMore})> mangaCatalog(
    EcoExtension extension,
    String query,
    int page,
  ) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoMangaCatalog',
      [extension.raw, query, page],
      timeout: const Duration(seconds: 80),
    );
    if (raw is! Map) return (items: const <Map<String, dynamic>>[], hasMore: false);
    return (items: _maps(raw['items']), hasMore: raw['hasMore'] == true);
  }

  static Future<Map<String, dynamic>> mangaDetail(EcoExtension extension, Map<String, dynamic> item) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoMangaDetail',
      [extension.raw, item],
      timeout: const Duration(seconds: 80),
    );
    return raw is Map ? Map<String, dynamic>.from(raw) : item;
  }

  static Future<List<Map<String, dynamic>>> mangaChapters(EcoExtension extension, Map<String, dynamic> item) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoMangaChapters',
      [extension.raw, item],
      timeout: const Duration(seconds: 80),
    );
    return _maps(raw);
  }

  static Future<List<String>> mangaPages(EcoExtension extension, Map<String, dynamic> item, Map<String, dynamic> chapter) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoMangaPages',
      [extension.raw, item, chapter],
      timeout: const Duration(seconds: 80),
    );
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((url) => url.startsWith('http')).toList();
  }

  static Future<({List<Map<String, dynamic>> items, bool hasMore})> novelSearch(
    EcoExtension extension,
    String query,
    int page,
  ) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoNovelSearch',
      [extension.raw, query, page],
      timeout: const Duration(seconds: 80),
    );
    if (raw is! Map) return (items: const <Map<String, dynamic>>[], hasMore: false);
    return (items: _maps(raw['items']), hasMore: raw['hasMore'] == true);
  }

  static Future<List<Map<String, dynamic>>> novelChapters(EcoExtension extension, String ownId) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoNovelChapters',
      [extension.raw, ownId],
      timeout: const Duration(seconds: 80),
    );
    return _maps(raw);
  }

  static Future<List<String>> novelText(EcoExtension extension, String chapterId) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ecoNovelText',
      [extension.raw, chapterId],
      timeout: const Duration(seconds: 80),
    );
    if (raw is! List) return const [];
    return raw.map((entry) => '$entry').where((entry) => entry.trim().isNotEmpty).toList();
  }
}
