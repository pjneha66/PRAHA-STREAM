import 'dart:convert';

import '../models/addon.dart';
import 'native_bridge.dart';

/// Hikari extensions — `.hiki` packages are loaded by the native host and
/// driven over the bridge, a port of the React app's `services/hikariExtensions.ts`.
class HikariService {
  static const String defaultRepo = 'https://raw.githubusercontent.com/codegeasse1/hikari-extensions/builds/repo.json';

  static String _resolveInput(String input) {
    var trimmed = input.trim();
    if (trimmed.startsWith('github.com/')) trimmed = 'https://$trimmed';
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      throw const NativeBridgeException('Enter an HTTPS Hikari repository URL.');
    }
    if (uri.host == 'github.com') {
      final parts = uri.pathSegments.where((segment) => segment.isNotEmpty).toList();
      if (parts.length >= 2) {
        final owner = parts[0];
        final repo = parts[1];
        if (parts.length == 2) {
          // Both the builds branch and the default branch are tried, like the
          // full app does.
          return 'https://raw.githubusercontent.com/$owner/$repo/builds/repo.json';
        }
        final kind = parts[2];
        if (kind == 'blob' && parts.length >= 5) {
          final branch = parts[3];
          final path = parts.sublist(4).join('/');
          return 'https://raw.githubusercontent.com/$owner/$repo/$branch/$path';
        }
      }
    }
    return uri.toString();
  }

  static Future<Map<String, dynamic>> loadRepo(String input) async {
    final resolved = _resolveInput(input);
    try {
      final value = await NativeBridge.invokeObject('hikiRepo', [resolved]);
      if (value != null) return value;
      throw const NativeBridgeException('The repository could not be read.');
    } on NativeBridgeException catch (error) {
      // A plain GitHub repository whose builds branch does not exist yet: try
      // its default branch's repo.json.
      if (resolved.endsWith('/builds/repo.json') && resolved.contains('raw.githubusercontent.com')) {
        final fallback = resolved.replaceFirst('/builds/repo.json', '/HEAD/repo.json');
        final value = await NativeBridge.invokeObject('hikiRepo', [fallback]);
        if (value != null) return value;
      }
      throw NativeBridgeException(error.message);
    }
  }

  static Future<Map<String, dynamic>> install(Map<String, dynamic> entry) async {
    final value = await NativeBridge.invokeObject('hikiInstall', [_jsonString(entry)]);
    return value ?? <String, dynamic>{};
  }

  static Future<List<Map<String, dynamic>>> installed() async =>
      NativeBridge.invokeList('hikiInstalled');

  static Future<void> setEnabled(String id, bool enabled) async {
    await NativeBridge.invoke('hikiSetEnabled', [id, enabled]);
  }

  static Future<List<Map<String, dynamic>>> providers(String id) async =>
      NativeBridge.invokeList('hikiProviders', [id]);

  static Future<List<Map<String, dynamic>>> catalogs(String key) async =>
      NativeBridge.invokeList('hikiCatalogs', [key]);

  static Future<List<Map<String, dynamic>>> browse(String key, String catalog, String query, {int page = 1}) async =>
      NativeBridge.invokeList('hikiBrowse', [key, catalog, query, page]);

  static Future<Map<String, dynamic>> details(String key, Map<String, dynamic> media) async =>
      (await NativeBridge.invokeObject('hikiDetails', [key, media])) ?? <String, dynamic>{};

  static Future<List<Map<String, dynamic>>> rawStreams(
    String key,
    Map<String, dynamic> media,
    Map<String, dynamic>? episode,
  ) async =>
      NativeBridge.invokeList('hikiStreams', [key, media, episode]);

  /// Turns Hikari's stream rows into PRAHA stream sources.
  static List<StreamSource> toStreams(String providerName, List<Map<String, dynamic>> rows) {
    final out = <StreamSource>[];
    for (var index = 0; index < rows.length; index += 1) {
      final row = rows[index];
      final infoHashRaw = '${row['infoHash'] ?? ''}'.trim();
      final infoHash = infoHashRaw.isEmpty ? null : infoHashRaw;
      final isTorrent = row['isTorrent'] == true &&
          infoHash != null &&
          RegExp(r'^[a-f\d]{40}$|^[a-z2-7]{32}$', caseSensitive: false).hasMatch(infoHash);
      final ytIdRaw = '${row['ytId'] ?? ''}'.trim();
      final youtube = RegExp(r'^[\w-]{11}$').hasMatch(ytIdRaw) && ytIdRaw.isNotEmpty ? ytIdRaw : null;
      final urlRaw = '${row['url'] ?? ''}'.trim();
      String? magnet;
      if (urlRaw.startsWith('magnet:?')) {
        magnet = urlRaw;
      } else if (isTorrent) {
        final trackers = (row['trackers'] is List) ? (row['trackers'] as List).map((t) => '$t') : const <String>[];
        magnet = 'magnet:?xt=urn:btih:$infoHash${trackers.map((t) => '&tr=${Uri.encodeComponent(t)}').join()}';
      }
      final url = magnet ?? (urlRaw.startsWith('http') ? urlRaw : null);
      if ((url == null || url.isEmpty) && youtube == null) continue;
      final headers = <String, String>{};
      if (row['headers'] is Map) {
        (row['headers'] as Map).forEach((key, value) {
          if (key is String && value != null) headers[key] = '$value';
        });
      }
      final subtitles = <Map<String, String>>[];
      if (row['subtitles'] is List) {
        for (final sub in row['subtitles'] as List) {
          if (sub is Map && sub['url'] is String && '${sub['url']}'.startsWith('http')) {
            subtitles.add({'url': '${sub['url']}', 'lang': '${sub['lang'] ?? ''}'});
          }
        }
      }
      out.add(StreamSource(
        addonName: providerName,
        addonId: 'hikari:$index',
        name: '${row['name'] ?? providerName}',
        title: '${row['name'] ?? providerName}',
        description: [
          if (row['isM3u8'] == true) 'HLS',
          if (row['isMpd'] == true) 'DASH',
          if (youtube != null) 'YouTube',
          if (subtitles.isNotEmpty) '${subtitles.length} subtitle${subtitles.length == 1 ? '' : 's'}',
        ].join(' · '),
        url: url,
        infoHash: isTorrent ? infoHash : null,
        headers: headers,
      ));
    }
    return out;
  }

  static String _jsonString(Map<String, dynamic> map) => jsonEncode(map);
}
