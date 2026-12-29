import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import 'engine_host.dart';

class PluginCatalogInfo {
  final String id;
  final String name;
  final String type;
  final String? filter;
  final List<String> genres;
  final bool search;

  const PluginCatalogInfo({required this.id, required this.name, this.type = 'movie', this.filter, this.genres = const [], this.search = false});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type, 'filter': filter, 'genres': genres, 'search': search, 'searchOnly': false, 'genreRequired': false};

  static PluginCatalogInfo? tryFromJson(dynamic raw, {String fallbackType = 'movie'}) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    return PluginCatalogInfo(
      id: id,
      name: (raw['name'] ?? id).toString().trim(),
      type: '${raw['type'] ?? fallbackType}',
      filter: raw['filter'] == null ? null : '${raw['filter']}',
      genres: (raw['genres'] as List?)?.map((entry) => '$entry').toList() ?? const [],
      search: raw['search'] != true ? false : true,
    );
  }
}

class PluginInfo {
  final String id;
  final String name;
  final String url;
  final String version;
  final String note;
  final List<String> types;
  final bool scraper;
  final bool vega;
  final List<PluginCatalogInfo> catalogs;
  final bool details;
  final bool comic;
  final bool enabled;

  const PluginInfo({
    required this.id,
    required this.name,
    required this.url,
    this.version = '',
    this.note = '',
    this.types = const ['movie', 'tv'],
    this.scraper = false,
    this.vega = false,
    this.catalogs = const [],
    this.details = false,
    this.comic = false,
    this.enabled = true,
  });

  PluginInfo copyWith({bool? enabled, List<PluginCatalogInfo>? catalogs}) => PluginInfo(
        id: id,
        name: name,
        url: url,
        version: version,
        note: note,
        types: types,
        scraper: scraper,
        vega: vega,
        catalogs: catalogs ?? this.catalogs,
        details: details,
        comic: comic,
        enabled: enabled ?? this.enabled,
      );

  String get kindLabel => vega ? 'Vega' : (scraper ? 'Scraper' : 'Plugin');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'version': version,
        'note': note,
        'types': types,
        'scraper': scraper,
        'vega': vega,
        'catalogs': catalogs.map((catalog) => catalog.toJson()).toList(),
        'details': details,
        'comic': comic,
        'enabled': enabled,
      };

  /// The engine's shape (no `enabled` flag — the engine only sees active plugins).
  Map<String, dynamic> toEngineJson() {
    final map = toJson();
    map.remove('enabled');
    return map;
  }

  static PluginInfo? tryFromJson(dynamic raw, {bool defaultEnabled = true}) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    final url = '${raw['url'] ?? ''}'.trim();
    if (id.isEmpty || url.isEmpty) return null;
    final catalogs = <PluginCatalogInfo>[];
    if (raw['catalogs'] is List) {
      for (final entry in raw['catalogs'] as List) {
        final parsed = PluginCatalogInfo.tryFromJson(entry, fallbackType: (raw['types'] as List?)?.isNotEmpty == true ? '${(raw['types'] as List).first}' : 'movie');
        if (parsed != null) catalogs.add(parsed);
      }
    }
    return PluginInfo(
      id: id,
      name: '${raw['name'] ?? id}',
      url: url,
      version: '${raw['version'] ?? ''}',
      note: '${raw['note'] ?? ''}',
      types: (raw['types'] as List?)?.map((entry) => '$entry').toList() ?? const ['movie', 'tv'],
      scraper: raw['scraper'] == true,
      vega: raw['vega'] == true,
      catalogs: catalogs,
      details: raw['details'] == true,
      comic: raw['comic'] == true,
      enabled: raw['enabled'] != false,
    );
  }
}

class PluginRepoInfo {
  final String url;
  final String name;
  final String kind;
  final bool enabled;
  final List<PluginInfo> plugins;
  final int installedAt;
  final int updatedAt;

  const PluginRepoInfo({
    required this.url,
    required this.name,
    this.kind = 'repo',
    this.enabled = true,
    this.plugins = const [],
    this.installedAt = 0,
    this.updatedAt = 0,
  });

  String get kindLabel => kind == 'vega' ? 'Vega manifest' : (kind == 'scrapers' ? 'Scraper list' : 'Plugin repo');

  int get enabledPluginCount => plugins.where((plugin) => plugin.enabled).length;

  PluginRepoInfo copyWith({bool? enabled, List<PluginInfo>? plugins, int? updatedAt}) => PluginRepoInfo(
        url: url,
        name: name,
        kind: kind,
        enabled: enabled ?? this.enabled,
        plugins: plugins ?? this.plugins,
        installedAt: installedAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'kind': kind,
        'enabled': enabled,
        'plugins': plugins.map((plugin) => plugin.toJson()).toList(),
        'installedAt': installedAt,
        'updatedAt': updatedAt,
      };

  static PluginRepoInfo? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final url = '${raw['url'] ?? ''}'.trim();
    if (url.isEmpty) return null;
    final plugins = <PluginInfo>[];
    if (raw['plugins'] is List) {
      for (final entry in raw['plugins'] as List) {
        final parsed = PluginInfo.tryFromJson(entry);
        if (parsed != null) plugins.add(parsed);
      }
    }
    return PluginRepoInfo(
      url: url,
      name: '${raw['name'] ?? ''}'.isEmpty ? url : '${raw['name']}',
      kind: '${raw['kind'] ?? 'repo'}',
      enabled: raw['enabled'] != false,
      plugins: plugins,
      installedAt: (raw['installedAt'] as num?)?.toInt() ?? 0,
      updatedAt: (raw['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Plugin repositories (repo.json, scraper lists and Vega manifests), their
/// plugins' catalogs and stream runs, executed in the shared JS engine sandbox.
class PluginService {
  PluginService({this.tmdbKey});

  static const String storageKey = 'praha3.plugin.repos';
  final String? tmdbKey;

  static String _hostLabel(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.replaceFirst(RegExp(r'^www\.'), '').isEmpty ? 'Plugin repository' : host.replaceFirst(RegExp(r'^www\.'), '');
  }

  Future<List<PluginRepoInfo>> repositories() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final repos = <PluginRepoInfo>[];
      for (final entry in decoded) {
        final parsed = PluginRepoInfo.tryFromJson(entry);
        if (parsed != null) repos.add(parsed);
      }
      return repos;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save(List<PluginRepoInfo> repos) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(repos.map((repo) => repo.toJson()).toList()));
  }

  Future<PluginRepoInfo> install(String rawUrl, {bool enabled = true}) async {
    final result = await EngineHost.instance.run<Object?>('pluginFetchRepo', [rawUrl.trim()], tmdbKey: tmdbKey, timeout: const Duration(seconds: 40));
    if (result is! Map) throw StateError('That repository could not be read.');
    final map = Map<String, dynamic>.from(result);
    final url = '${map['url'] ?? rawUrl}'.trim();
    final plugins = <PluginInfo>[];
    if (map['plugins'] is List) {
      for (final entry in map['plugins'] as List) {
        final parsed = PluginInfo.tryFromJson(entry, defaultEnabled: true);
        if (parsed != null) plugins.add(parsed);
      }
    }
    // A Vega provider's catalogs are described by running its catalog module.
    final described = <PluginInfo>[];
    for (final plugin in plugins) {
      if (plugin.vega && plugin.catalogs.isEmpty) {
        try {
          final answer = await EngineHost.instance.run<Object?>(
            'pluginRun',
            [plugin.toEngineJson(), <String, dynamic>{}, '__vyseDescribe', null, null],
            tmdbKey: tmdbKey,
            timeout: const Duration(seconds: 30),
          );
          if (answer is Map && answer['ok'] == true) {
            final value = answer['value'];
            final catalogs = <PluginCatalogInfo>[];
            if (value is Map && value['catalogs'] is List) {
              for (var i = 0; i < (value['catalogs'] as List).length; i++) {
                final rawCatalog = (value['catalogs'] as List)[i];
                final catalog = rawCatalog is Map
                    ? PluginCatalogInfo.tryFromJson({...rawCatalog, 'id': rawCatalog['id'] ?? rawCatalog['value'] ?? 'catalog-$i'}, fallbackType: plugin.types.isEmpty ? 'movie' : plugin.types.first)
                    : null;
                if (catalog != null) catalogs.add(catalog);
              }
            }
            described.add(plugin.copyWith(catalogs: catalogs));
            continue;
          }
        } catch (_) {
          // A provider that cannot be described keeps its empty catalog list.
        }
      }
      described.add(plugin);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await repositories();
    final previous = existing.where((repo) => repo.url == url).toList();
    final enabledById = <String, bool>{};
    if (previous.isNotEmpty) {
      for (final plugin in previous.first.plugins) {
        enabledById[plugin.id] = plugin.enabled;
      }
    }
    final repo = PluginRepoInfo(
      url: url,
      name: '${map['name'] ?? ''}'.trim().isEmpty ? _hostLabel(url) : '${map['name']}'.trim(),
      kind: '${map['kind'] ?? 'repo'}',
      enabled: previous.isNotEmpty ? previous.first.enabled : enabled,
      plugins: [for (final plugin in described) enabledById.containsKey(plugin.id) ? plugin.copyWith(enabled: enabledById[plugin.id]) : plugin],
      installedAt: previous.isNotEmpty ? previous.first.installedAt : now,
      updatedAt: now,
    );
    final next = [...existing.where((entry) => entry.url != url), repo];
    await _save(next);
    return repo;
  }

  Future<PluginRepoInfo> refresh(PluginRepoInfo repo) => install(repo.url, enabled: repo.enabled);

  Future<void> setRepoEnabled(String url, bool enabled) async {
    final repos = await repositories();
    await _save([
      for (final repo in repos) repo.url == url ? repo.copyWith(enabled: enabled, updatedAt: DateTime.now().millisecondsSinceEpoch) : repo,
    ]);
  }

  Future<void> setPluginEnabled(String url, String pluginId, bool enabled) async {
    final repos = await repositories();
    await _save([
      for (final repo in repos)
        repo.url == url
            ? repo.copyWith(
                updatedAt: DateTime.now().millisecondsSinceEpoch,
                plugins: [for (final plugin in repo.plugins) plugin.id == pluginId ? plugin.copyWith(enabled: enabled) : plugin],
              )
            : repo,
      ]);
  }

  Future<void> remove(String url) async {
    final repos = await repositories();
    await _save(repos.where((repo) => repo.url != url).toList());
  }

  /// Runs every enabled plugin that serves [isTv] and answers its streams.
  Future<List<StreamSource>> findStreams(
    List<PluginRepoInfo> repos, {
    required Map<String, dynamic> query,
    required bool isTv,
  }) async {
    final wantedType = isTv ? 'tv' : 'movie';
    final out = <StreamSource>[];
    for (final repo in repos) {
      if (!repo.enabled) continue;
      for (final plugin in repo.plugins) {
        if (!plugin.enabled || plugin.comic) continue;
        final types = plugin.types.isEmpty ? const ['movie', 'tv'] : plugin.types;
        if (!types.contains(wantedType)) continue;
        try {
          final answer = await EngineHost.instance.run<Object?>(
            'pluginRun',
            [plugin.toEngineJson(), query, '', null, null],
            tmdbKey: tmdbKey,
            timeout: const Duration(seconds: 32),
          );
          if (answer is! Map || answer['ok'] != true) continue;
          final streams = answer['streams'];
          if (streams is List) {
            for (final entry in streams) {
              if (entry is Map) {
                final mapped = StreamSource.tryFromEngineJson(Map<String, dynamic>.from(entry));
                if (mapped != null) out.add(mapped);
              }
            }
          }
        } catch (_) {
          // One failing plugin never blocks the rest.
        }
      }
    }
    return out;
  }

  /// Asks one plugin an entry function (catalog pages, title details).
  Future<Object?> askPlugin(PluginInfo plugin, String entry, Object args) async {
    final answer = await EngineHost.instance.run<Object?>(
      'pluginRun',
      [plugin.toEngineJson(), <String, dynamic>{}, entry, args, null],
      tmdbKey: tmdbKey,
      timeout: const Duration(seconds: 32),
    );
    if (answer is Map && answer['ok'] == true) return answer['value'];
    if (answer is Map) throw StateError('${answer['error'] ?? 'The plugin failed.'}');
    return null;
  }
}
