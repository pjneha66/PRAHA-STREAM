import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import 'js_sandbox.dart';

class NuvioException implements Exception {
  final String message;
  const NuvioException(this.message);
  @override
  String toString() => message;
}

/// One scraper inside an installed repository: its manifest entry and code.
class NuvioScraper {
  final String id;
  final String name;
  final String version;
  final String filename;
  final String repositoryUrl;
  final bool enabled;
  final bool manifestEnabled;
  final List<String> supportedTypes;
  final String code;
  final String? description;
  final String? language;

  const NuvioScraper({
    required this.id,
    required this.name,
    required this.version,
    required this.filename,
    required this.repositoryUrl,
    this.enabled = true,
    this.manifestEnabled = true,
    this.supportedTypes = const ['movie', 'tv'],
    required this.code,
    this.description,
    this.language,
  });

  NuvioScraper copyWith({bool? enabled}) => NuvioScraper(
        id: id,
        name: name,
        version: version,
        filename: filename,
        repositoryUrl: repositoryUrl,
        enabled: enabled ?? this.enabled,
        manifestEnabled: manifestEnabled,
        supportedTypes: supportedTypes,
        code: code,
        description: description,
        language: language,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'version': version,
        'filename': filename,
        'repository_url': repositoryUrl,
        'enabled': enabled,
        'manifest_enabled': manifestEnabled,
        'supported_types': supportedTypes,
        'code': code,
        'description': description,
        'language': language,
      };

  static NuvioScraper? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final name = json['name'] as String?;
    final code = json['code'] as String?;
    if (id == null || name == null || code == null) return null;
    return NuvioScraper(
      id: id,
      name: name,
      version: (json['version'] as String?) ?? '0.0.0',
      filename: (json['filename'] as String?) ?? '',
      repositoryUrl: (json['repository_url'] as String?) ?? '',
      enabled: (json['enabled'] as bool?) ?? true,
      manifestEnabled: (json['manifest_enabled'] as bool?) ?? true,
      supportedTypes: (json['supported_types'] as List?)?.whereType<String>().toList() ?? const ['movie', 'tv'],
      code: code,
      description: json['description'] as String?,
      language: json['language'] as String?,
    );
  }
}

class NuvioRepository {
  final String manifestUrl;
  final String name;
  final String version;
  final String? description;
  final String? author;
  final bool enabled;
  final List<NuvioScraper> scrapers;
  final int installedAt;
  final int updatedAt;

  const NuvioRepository({
    required this.manifestUrl,
    required this.name,
    required this.version,
    this.description,
    this.author,
    this.enabled = true,
    required this.scrapers,
    required this.installedAt,
    required this.updatedAt,
  });

  NuvioRepository copyWith({bool? enabled, List<NuvioScraper>? scrapers}) => NuvioRepository(
        manifestUrl: manifestUrl,
        name: name,
        version: version,
        description: description,
        author: author,
        enabled: enabled ?? this.enabled,
        scrapers: scrapers ?? this.scrapers,
        installedAt: installedAt,
        updatedAt: updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'manifest_url': manifestUrl,
        'name': name,
        'version': version,
        'description': description,
        'author': author,
        'enabled': enabled,
        'scrapers': [for (final scraper in scrapers) scraper.toJson()],
        'installed_at': installedAt,
        'updated_at': updatedAt,
      };

  static NuvioRepository? tryFromJson(Map<String, dynamic> json) {
    final manifestUrl = json['manifest_url'] as String?;
    final name = json['name'] as String?;
    if (manifestUrl == null || name == null) return null;
    final scrapers = <NuvioScraper>[];
    if (json['scrapers'] is List) {
      for (final entry in json['scrapers'] as List) {
        if (entry is Map) {
          final scraper = NuvioScraper.tryFromJson(Map<String, dynamic>.from(entry));
          if (scraper != null) scrapers.add(scraper);
        }
      }
    }
    return NuvioRepository(
      manifestUrl: manifestUrl,
      name: name,
      version: (json['version'] as String?) ?? '',
      description: json['description'] as String?,
      author: json['author'] as String?,
      enabled: (json['enabled'] as bool?) ?? true,
      scrapers: scrapers,
      installedAt: (json['installed_at'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }
}

class NuvioSearchResult {
  final List<StreamSource> streams;
  final List<String> errors;
  const NuvioSearchResult({required this.streams, required this.errors});
}

/// Nuvio repositories and scrapers — a port of the React app's
/// `services/nuvioService.ts`. A repository is a `manifest.json` listing its
/// scrapers; each scraper is a JS module whose `getStreams(tmdbId, mediaType,
/// season, episode)` returns a list of streams. Scrapers run in the QuickJS
/// sandbox with `fetch`, cheerio and CryptoJS available.
class NuvioService {
  NuvioService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static const String _prefsKey = 'praha3.nuvio.repos';
  static const int maxScraperCodeLength = 200000;
  static const String _tmdbPlaceholder = '__PRAHA_TMDB__';

  final http.Client _http;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  static String normalizeRepositoryUrl(String rawUrl) {
    var value = rawUrl.trim();
    if (value.isEmpty) throw const NuvioException('Paste a Nuvio repository URL to continue.');
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(value)) value = 'https://$value';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      throw const NuvioException('That does not look like a valid repository URL.');
    }
    var path = uri.path;
    if (!path.endsWith('/manifest.json')) {
      path = '${path.replaceAll(RegExp(r'/$'), '')}/manifest.json';
    }
    return uri.replace(path: path).removeFragment().toString();
  }

  static String _normalizeType(String type) {
    final lower = type.toLowerCase();
    return const ['series', 'show', 'other'].contains(lower) ? 'tv' : lower;
  }

  Future<String> _fetchText(String url, {int timeoutSeconds = 20}) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url)).timeout(Duration(seconds: timeoutSeconds));
    } on TimeoutException {
      throw const NuvioException('The repository took too long to answer.');
    } catch (_) {
      throw const NuvioException('Could not reach the repository. Check the URL.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NuvioException('HTTP ${response.statusCode} while loading ${Uri.tryParse(url)?.host ?? 'the repository'}.');
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (text.trimLeft().startsWith('<')) {
      throw NuvioException(
          'That repository URL returned an HTML page instead of JSON. Check the URL — ${Uri.tryParse(url)?.host ?? 'the host'} may be offline or moved.');
    }
    return text;
  }

  Future<NuvioRepository> fetchRepository(String rawUrl, {NuvioRepository? previous}) async {
    final manifestUrl = normalizeRepositoryUrl(rawUrl);
    final payload = await _fetchText(manifestUrl);
    Object? manifest;
    try {
      manifest = jsonDecode(payload);
    } catch (_) {
      throw const NuvioException('The repository manifest is not valid JSON.');
    }
    if (manifest is! Map) throw const NuvioException('The repository manifest is not valid JSON.');
    final name = '${manifest['name'] ?? ''}'.trim();
    final version = '${manifest['version'] ?? ''}'.trim();
    final rows = manifest['scrapers'];
    if (name.isEmpty || version.isEmpty || rows is! List || rows.isEmpty) {
      throw const NuvioException('A Nuvio manifest needs a name, version, and at least one scraper.');
    }
    final baseUrl = manifestUrl.split('?')[0].replaceFirst(RegExp(r'/manifest\.json$'), '');
    final previousScrapers = <String, NuvioScraper>{
      for (final scraper in previous?.scrapers ?? const <NuvioScraper>[]) scraper.id: scraper,
    };
    final scrapers = <NuvioScraper>[];
    for (final info in rows) {
      if (info is! Map) continue;
      try {
        final infoId = '${info['id'] ?? ''}';
        final infoName = '${info['name'] ?? ''}';
        final infoVersion = '${info['version'] ?? ''}';
        final filename = '${info['filename'] ?? ''}';
        if (infoId.isEmpty || infoName.isEmpty || infoVersion.isEmpty || filename.isEmpty) continue;
        final codeUrl = RegExp(r'^https?://').hasMatch(filename)
            ? filename
            : '$baseUrl/${filename.replaceFirst(RegExp(r'^/'), '')}';
        final code = await _fetchText(codeUrl);
        if (code.length > maxScraperCodeLength) {
          throw NuvioException(
              'Scraper $infoName is ${(code.length / 1024).round()} KB, over the ${maxScraperCodeLength ~/ 1000} KB limit.');
        }
        final id = '${manifestUrl.toLowerCase()}:$infoId';
        final old = previousScrapers[id];
        final manifestEnabled = info['enabled'] != false;
        scrapers.add(NuvioScraper(
          id: id,
          name: infoName,
          version: infoVersion,
          filename: filename,
          repositoryUrl: manifestUrl,
          enabled: manifestEnabled ? (old?.enabled ?? true) : false,
          manifestEnabled: manifestEnabled,
          supportedTypes: (info['supportedTypes'] is List)
              ? (info['supportedTypes'] as List).map((e) => '$e').toList()
              : const ['movie', 'tv'],
          code: code,
          description: info['description'] is String ? info['description'] as String : null,
          language: info['language'] is String ? info['language'] as String : null,
        ));
      } catch (_) {
        // A broken scraper file is skipped, not the whole repository.
      }
    }
    if (scrapers.isEmpty) {
      throw const NuvioException('The repository loaded, but none of its scraper files could be fetched. Check the repository URLs.');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    return NuvioRepository(
      manifestUrl: manifestUrl,
      name: name,
      version: version,
      description: manifest['description'] is String ? manifest['description'] as String : null,
      author: manifest['author'] is String ? manifest['author'] as String : null,
      enabled: previous?.enabled ?? true,
      scrapers: scrapers,
      installedAt: previous?.installedAt ?? now,
      updatedAt: now,
    );
  }

  Future<List<NuvioRepository>> repositories() async {
    final prefs = await _prefs;
    try {
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return const [];
      final out = <NuvioRepository>[];
      for (final entry in jsonDecode(raw) as List) {
        if (entry is Map) {
          final repo = NuvioRepository.tryFromJson(Map<String, dynamic>.from(entry));
          if (repo != null) out.add(repo);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveRepositories(List<NuvioRepository> repos) async {
    final prefs = await _prefs;
    prefs.setString(_prefsKey, jsonEncode([for (final repo in repos) repo.toJson()]));
  }

  Future<List<NuvioRepository>> install(String rawUrl) async {
    final repos = await repositories();
    final manifestUrl = normalizeRepositoryUrl(rawUrl);
    final previous = repos.where((repo) => repo.manifestUrl == manifestUrl).firstOrNull;
    final installed = await fetchRepository(rawUrl, previous: previous);
    final next = [installed, ...repos.where((repo) => repo.manifestUrl != manifestUrl)];
    await saveRepositories(next);
    return next;
  }

  Future<List<NuvioRepository>> remove(String manifestUrl) async {
    final repos = await repositories();
    final next = repos.where((repo) => repo.manifestUrl != manifestUrl).toList();
    await saveRepositories(next);
    return next;
  }

  Future<List<NuvioRepository>> setRepositoryEnabled(String manifestUrl, bool enabled) async {
    final repos = await repositories();
    final next = [
      for (final repo in repos) repo.manifestUrl == manifestUrl ? repo.copyWith(enabled: enabled) : repo,
    ];
    await saveRepositories(next);
    return next;
  }

  Future<List<NuvioRepository>> setScraperEnabled(String scraperId, bool enabled) async {
    final repos = await repositories();
    final next = [
      for (final repo in repos)
        repo.copyWith(scrapers: [
          for (final scraper in repo.scrapers) scraper.id == scraperId ? scraper.copyWith(enabled: enabled) : scraper,
        ]),
    ];
    await saveRepositories(next);
    return next;
  }

  /// Asks every enabled scraper for streams, in parallel, best-effort: one
  /// failing scraper is reported and the rest still answer.
  Future<NuvioSearchResult> findStreams(
    List<NuvioRepository> repos, {
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    Map<String, Map<String, Object?>> scraperSettings = const {},
    String? tmdbKey,
  }) async {
    final type = _normalizeType(mediaType);
    final jobs = <({NuvioScraper scraper, String repositoryName})>[];
    for (final repo in repos) {
      if (!repo.enabled) continue;
      for (final scraper in repo.scrapers) {
        if (!scraper.enabled) continue;
        if (!scraper.supportedTypes.map(_normalizeType).contains(type)) continue;
        jobs.add((scraper: scraper, repositoryName: repo.name));
      }
    }
    final streams = <StreamSource>[];
    final errors = <String>[];
    await Future.wait(jobs.map((job) async {
      try {
        final found = await runScraper(
          job.scraper,
          repositoryName: job.repositoryName,
          tmdbId: tmdbId,
          mediaType: type,
          season: season,
          episode: episode,
          settings: scraperSettings[job.scraper.id] ?? const {},
          tmdbKey: tmdbKey,
        );
        streams.addAll(found);
      } catch (error) {
        errors.add('${job.scraper.name}: ${error is NuvioException ? error.message : 'Scraper failed.'}');
      }
    }));
    return NuvioSearchResult(streams: streams, errors: errors);
  }

  /// Runs one scraper and turns its answer into PRAHA stream sources.
  Future<List<StreamSource>> runScraper(
    NuvioScraper scraper, {
    required String repositoryName,
    required String tmdbId,
    required String mediaType,
    int? season,
    int? episode,
    Map<String, Object?> settings = const {},
    String? tmdbKey,
  }) async {
    final sandbox = await JsSandbox.create(tmdbKey: tmdbKey);
    Object? raw;
    try {
      raw = await sandbox.call(
        scraper.code,
        'getStreams',
        [tmdbId, mediaType, season, episode],
        globals: {
          'SCRAPER_ID': scraper.id,
          'SCRAPER_SETTINGS': settings,
          'TMDB_API_KEY': _tmdbPlaceholder,
        },
        timeout: const Duration(seconds: 20),
      );
    } on JsSandboxException catch (error) {
      throw NuvioException(error.message);
    } finally {
      sandbox.dispose();
    }
    return normalizeResults(raw, scraper, repositoryName);
  }

  static List<StreamSource> normalizeResults(Object? raw, NuvioScraper scraper, String repositoryName) {
    if (raw is! List) return const [];
    final out = <StreamSource>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final infoHash = '${item['infoHash'] ?? ''}'.trim();
      String url = item['url'] is String ? (item['url'] as String).trim() : '';
      if (url.isEmpty && item['url'] is Map) url = '${(item['url'] as Map)['url'] ?? ''}'.trim();
      if (url.isEmpty && infoHash.isEmpty) continue;
      final playableUrl = RegExp(r'^https?://').hasMatch(url) ? url : null;
      final title = '${item['title'] ?? item['name'] ?? 'Stream'}'.trim();
      final quality = item['quality'];
      final size = item['size'];
      final language = item['language'];
      final seeders = int.tryParse('${item['seeders'] ?? ''}');
      final peers = int.tryParse('${item['peers'] ?? ''}');
      final description = [
        if (quality != null && '$quality'.isNotEmpty) '$quality',
        if (size != null && '$size'.isNotEmpty) '$size',
        if (language != null && '$language'.isNotEmpty) '$language',
        if (seeders != null && seeders > 0) 'seeders $seeders',
        if (peers != null && peers > 0) 'peers $peers',
      ].join(' · ');
      final headers = <String, String>{};
      if (item['headers'] is Map) {
        (item['headers'] as Map).forEach((key, value) {
          if (key is String && value is String) headers[key] = value;
        });
      }
      final referer = item['referer'];
      if (referer is String && referer.isNotEmpty) headers['Referer'] = referer;
      out.add(StreamSource(
        addonName: repositoryName,
        addonId: 'nuvio:${scraper.id}',
        name: '${item['provider'] ?? scraper.name}',
        title: title.isEmpty ? 'Stream' : title,
        description: description,
        url: playableUrl ?? (infoHash.isEmpty ? (url.isNotEmpty ? url : null) : null),
        infoHash: infoHash.isEmpty ? null : infoHash,
        headers: headers,
        sourceType: 'nuvio',
      ));
    }
    return out;
  }

  void dispose() => _http.close();
}
