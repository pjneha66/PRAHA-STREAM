import '../models/addon.dart';
import 'native_bridge.dart';

/// CloudStream extensions — a typed wrapper over the native bridge, a port of
/// the React app's `services/cloudstreamService.ts`. A `.cs3` is a zip of
/// Dalvik bytecode, so installing and running one happens in the Android host;
/// this side reads and drives it.
class CloudStreamService {
  static bool get available => true;

  static List<Map<String, dynamic>> _mapList(Object? value) {
    if (value is List) {
      return [
        for (final entry in value)
          if (entry is Map) Map<String, dynamic>.from(entry),
      ];
    }
    return const [];
  }

  // ── Repositories ──────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> repositories() async =>
      _mapList(await NativeBridge.invokeJson('csRepositories'));

  static Future<Map<String, dynamic>> addRepository(String input) async =>
      (await NativeBridge.invokeObject('csAddRepository', [input])) ?? <String, dynamic>{};

  static Future<void> removeRepository(String url) async {
    await NativeBridge.invoke('csRemoveRepository', [url]);
  }

  static Future<List<Map<String, dynamic>>> repoPlugins(String repositoryUrl) async =>
      _mapList(await NativeBridge.invokeJson('csRepoPlugins', [repositoryUrl]));

  // ── Installed extensions ──────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> installedPlugins() async =>
      _mapList(await NativeBridge.invokeJson('csPlugins'));

  static Future<bool> installPlugin(String repositoryUrl, String internalName) async {
    final value = await NativeBridge.invoke('csInstallPlugin', [repositoryUrl, internalName]);
    return value == true;
  }

  static Future<void> uninstallPlugin(String internalName) async {
    await NativeBridge.invoke('csUninstallPlugin', [internalName]);
  }

  static Future<List<String>> updatePlugins() async {
    final value = await NativeBridge.invokeJson('csUpdatePlugins');
    if (value is List) return value.map((entry) => '$entry').toList();
    return const [];
  }

  static Future<List<String>> installMissing(bool includeNew, {List<String> languages = const []}) async {
    final value = await NativeBridge.invokeJson('csInstallMissing', [includeNew, languages]);
    if (value is List) return value.map((entry) => '$entry').toList();
    return const [];
  }

  static Future<String?> pluginFile(String internalName) async {
    final value = await NativeBridge.invoke('csOpenPluginFile', [internalName]);
    return value is String && value.isNotEmpty ? value : null;
  }

  // ── Providers ─────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> providers() async =>
      _mapList(await NativeBridge.invokeJson('csProviders'));

  // ── Home, catalogs, search ────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> home({List<String>? apiNames}) async =>
      _mapList(await NativeBridge.invokeJson('csHome', [apiNames]));

  static Future<List<Map<String, dynamic>>> catalogs({List<String>? apiNames}) async =>
      _mapList(await NativeBridge.invokeJson('csCatalogs', [apiNames]));

  static Future<void> setCatalogEnabled(String apiName, String section, bool enabled) async {
    await NativeBridge.invoke('csSetCatalogEnabled', [apiName, section, enabled]);
  }

  static Future<List<Map<String, dynamic>>> search(String query, {List<String>? apiNames}) async =>
      _mapList(await NativeBridge.invokeJson('csSearch', [query, apiNames]));

  // ── Title page and sources ────────────────────────────────────────────────

  static Future<Map<String, dynamic>> loadTitle(String apiName, String url) async {
    final value = await NativeBridge.invokeObject('csLoad', [apiName, url]);
    if (value == null) throw const NativeBridgeException('The extension could not load that title.');
    return value;
  }

  static Future<Map<String, dynamic>> getLinks(String apiName, String data) async {
    final value = await NativeBridge.invokeObject('csLinks', [apiName, data]);
    return value ?? {'links': <dynamic>[], 'subtitles': <dynamic>[]};
  }

  static Future<void> prefetch(String apiName, String data) async {
    try {
      await NativeBridge.invoke('csPrefetch', [apiName, data]);
    } catch (_) {
      // A prefetch is a convenience only.
    }
  }

  // ── Settings ──────────────────────────────────────────────────────────────

  static Future<Map<String, dynamic>> settings() async =>
      (await NativeBridge.invokeObject('csSettings')) ??
      {
        'sourcesTimeoutSeconds': 45,
        'preferredQuality': 0,
        'audioLanguage': '',
        'prepareSources': true,
        'allowAdult': false,
        'jsDelivr': false,
      };

  static Future<void> setSettings(Map<String, dynamic> patch) async {
    await NativeBridge.invoke('csSetSettings', [patch]);
  }

  static Future<bool> jsDelivr() async => (await NativeBridge.invoke('csJsDelivr')) == true;

  static Future<void> setJsDelivr(bool enabled) async {
    await NativeBridge.invoke('csSetJsDelivr', [enabled]);
  }

  // ── Conversion to PRAHA's source list ─────────────────────────────────────

  static String? qualityLabel(num? quality) {
    if (quality == null || quality <= 0) return null;
    if (quality >= 2160) return '4K';
    if (quality >= 1080) return '1080p';
    if (quality >= 720) return '720p';
    if (quality >= 480) return '480p';
    if (quality >= 360) return '360p';
    if (quality >= 240) return '240p';
    return '${quality.round()}p';
  }

  /// Turns an extension's links into PRAHA's [StreamSource] shape, so the
  /// existing source list and player can play them without a CloudStream path.
  static List<StreamSource> toStreamResults(String apiName, Map<String, dynamic>? links) {
    final rawLinks = links?['links'];
    if (rawLinks is! List) return const [];
    final subtitles = <Map<String, String>>[];
    final rawSubtitles = links?['subtitles'];
    if (rawSubtitles is List) {
      for (final sub in rawSubtitles) {
        if (sub is Map && sub['url'] is String && '${sub['url']}'.isNotEmpty) {
          subtitles.add({'url': '${sub['url']}', 'lang': '${sub['lang'] ?? ''}'});
        }
      }
    }
    final out = <StreamSource>[];
    for (final link in rawLinks) {
      if (link is! Map) continue;
      final url = link['url'];
      if (url is! String || url.isEmpty) continue;
      final headers = <String, String>{};
      if (link['headers'] is Map) {
        (link['headers'] as Map).forEach((key, value) {
          if (key is String && value != null) headers[key] = '$value';
        });
      }
      final referer = link['referer'];
      if (referer is String && referer.isNotEmpty) {
        headers.putIfAbsent('Referer', () => referer);
      }
      final source = '${link['source'] ?? apiName}';
      final name = '${link['name'] ?? ''}';
      out.add(StreamSource(
        addonName: apiName,
        addonId: 'cloudstream:$apiName',
        name: name.isNotEmpty ? name : source,
        title: [source, if (name.isNotEmpty) name].where((part) => part.isNotEmpty).join(' · '),
        description: [
          if (qualityLabel(num.tryParse('${link['quality'] ?? ''}')) != null)
            qualityLabel(num.tryParse('${link['quality'] ?? ''}'))!,
          if (link['type'] != null && '${link['type']}' != 'UNKNOWN') '${link['type']}'.toLowerCase(),
          if (subtitles.isNotEmpty) '${subtitles.length} subtitle${subtitles.length == 1 ? '' : 's'}',
        ].join(' · '),
        url: url,
        headers: headers,
      ));
    }
    return out;
  }
}
