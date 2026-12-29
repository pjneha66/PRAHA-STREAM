import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/addon.dart';
import '../models/media_item.dart';

class AddonException implements Exception {
  final String message;
  const AddonException(this.message);

  @override
  String toString() => message;
}

/// Speaks the Stremio addon protocol: a manifest at `/manifest.json` and
/// streams at `/stream/{type}/{id}.json`. Any Stremio/Nuvio-compatible addon
/// works without per-addon code.
class AddonClient {
  AddonClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Turns whatever the user pasted into a manifest URL:
  /// `v3-cinemeta.strem.io` → `https://v3-cinemeta.strem.io/manifest.json`,
  /// `stremio://…` is upgraded to https, trailing slashes are dropped.
  static String normalizeManifestUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) {
      throw const AddonException('Paste an addon URL first.');
    }
    if (value.toLowerCase().startsWith('stremio://')) {
      value = 'https://${value.substring('stremio://'.length)}';
    }
    if (!value.toLowerCase().startsWith('http://') && !value.toLowerCase().startsWith('https://')) {
      value = 'https://$value';
    }
    value = value.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      throw const AddonException('That does not look like a valid addon URL.');
    }
    if (value.toLowerCase().endsWith('.json')) return value;
    return '$value/manifest.json';
  }

  static String baseFromManifest(String manifestUrl) =>
      manifestUrl.replaceAll(RegExp(r'/manifest\.json$', caseSensitive: false), '');

  Future<Map<String, dynamic>> _getJson(String url) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url), headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 18));
    } on TimeoutException {
      throw const AddonException('The addon took too long to answer.');
    } catch (_) {
      throw const AddonException('Could not reach the addon.');
    }
    if (response.statusCode == 404) {
      throw const AddonException('The addon answered 404 Not Found.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AddonException('The addon answered ${response.statusCode}.');
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const AddonException('The addon did not return valid JSON.');
    }
    throw const AddonException('The addon did not return a manifest object.');
  }

  Future<Addon> fetchManifest(String rawUrl) async {
    final manifestUrl = normalizeManifestUrl(rawUrl);
    final json = await _getJson(manifestUrl);
    final id = (json['id'] as String?)?.trim() ?? '';
    final name = (json['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty) {
      throw const AddonException('That URL answered, but it is not a Stremio addon manifest.');
    }

    final resources = <String>[];
    if (json['resources'] is List) {
      for (final entry in json['resources'] as List) {
        if (entry is String) resources.add(entry);
        if (entry is Map && entry['name'] is String) resources.add(entry['name'] as String);
      }
    }
    final catalogs = <String>[];
    final catalogDefs = <AddonCatalog>[];
    if (json['catalogs'] is List) {
      for (final entry in json['catalogs'] as List) {
        if (entry is! Map) continue;
        final type = entry['type'] as String? ?? '';
        final catalogId = entry['id'] as String? ?? '';
        final catalogName = entry['name'] as String? ?? catalogId;
        if (catalogId.isEmpty) continue;
        final effectiveType = type.isEmpty ? 'movie' : type;
        catalogs.add('$effectiveType · $catalogName');
        catalogDefs.add(AddonCatalog(
          type: effectiveType,
          id: catalogId,
          name: catalogName.trim().isEmpty ? catalogId : catalogName.trim(),
        ));
      }
    }
    final types = <String>[];
    if (json['types'] is List) {
      for (final entry in json['types'] as List) {
        if (entry is String) types.add(entry);
      }
    }
    final logo = (json['logo'] as String?)?.trim();
    return Addon(
      manifestUrl: manifestUrl,
      baseUrl: baseFromManifest(manifestUrl),
      id: id,
      name: name,
      version: (json['version'] as String?) ?? '',
      description: ((json['description'] as String?) ?? '').trim(),
      types: types,
      resources: resources.toSet().toList(),
      catalogs: catalogs,
      catalogDefs: catalogDefs,
      logo: logo != null && logo.startsWith('http') ? logo : null,
    );
  }

  /// One catalog's metas (the Shorts tab and other catalog rails).
  Future<List<MediaItem>> fetchCatalog(
    Addon addon, {
    required String type,
    required String id,
    int skip = 0,
  }) async {
    if (!addon.supportsCatalog) return const [];
    final suffix = skip > 0 ? '/skip=$skip' : '';
    final url = '${addon.baseUrl}/catalog/$type/${Uri.encodeComponent(id)}$suffix.json';
    final json = await _getJson(url);
    final metas = json['metas'];
    if (metas is! List) return const [];
    final items = <MediaItem>[];
    for (final entry in metas) {
      if (entry is! Map) continue;
      final mapped = MediaItem.tryFromStremio(Map<String, dynamic>.from(entry), streamType: type);
      if (mapped != null) items.add(mapped);
    }
    return items;
  }

  /// Streams for one title. For series pass the IMDb id plus `:season:episode`
  /// as the id (`tt0944947:1:2`), which is the Stremio convention every stream
  /// addon understands.
  Future<List<StreamSource>> fetchStreams(Addon addon, {required String type, required String id}) async {
    if (!addon.supportsStreams) return const [];
    final url = '${addon.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json';
    final json = await _getJson(url);
    final rawStreams = json['streams'];
    if (rawStreams is! List) return const [];
    final streams = <StreamSource>[];
    for (final entry in rawStreams) {
      if (entry is! Map) continue;
      final url = (entry['url'] as String?)?.trim();
      final infoHash = (entry['infoHash'] as String?)?.trim();
      if ((url == null || url.isEmpty) && (infoHash == null || infoHash.isEmpty)) continue;
      final headers = <String, String>{};
      final hints = entry['behaviorHints'];
      if (hints is Map && hints['headers'] is Map) {
        (hints['headers'] as Map).forEach((key, value) {
          if (key is String && value is String) headers[key] = value;
        });
      }
      streams.add(StreamSource(
        addonName: addon.name,
        addonId: addon.id,
        name: entry['name'] as String?,
        title: entry['title'] as String?,
        description: entry['description'] as String?,
        url: (url == null || url.isEmpty) ? null : url,
        infoHash: (infoHash == null || infoHash.isEmpty) ? null : infoHash,
        headers: headers,
        sourceType: 'stremio',
      ));
    }
    return streams;
  }

  void dispose() => _http.close();
}
