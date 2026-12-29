import 'dart:convert';

import 'package:http/http.dart' as http;

class UpdateInfo {
  final bool hasUpdate;
  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String apkUrl;
  final String apkName;
  final String htmlUrl;

  const UpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.apkUrl,
    required this.apkName,
    required this.htmlUrl,
  });
}

/// Port of services/autoUpdateService.ts adapted to the Flutter preview's
/// release train: releases carry `flutter-vX.Y.Z` tags and are GitHub
/// pre-releases, so the preview defaults to the beta channel.
class AutoUpdateService {
  AutoUpdateService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const String repo = 'pjneha66/PRAHA-STREAM';

  static List<int> _parseVersion(String value) {
    final clean = value.replaceFirst(RegExp(r'^flutter-', caseSensitive: false), '').replaceFirst(RegExp(r'^v', caseSensitive: false), '').trim();
    final core = clean.split('-').first;
    final parts = core.split('.').map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts.sublist(0, 3);
  }

  /// True when [latest] is strictly newer than [current] (semver core).
  static bool isNewerVersion(String current, String latest) {
    final currentParts = _parseVersion(current);
    final latestParts = _parseVersion(latest);
    for (var i = 0; i < 3; i++) {
      if (latestParts[i] != currentParts[i]) return latestParts[i] > currentParts[i];
    }
    return false;
  }

  /// Picks the device-appropriate APK asset (universal first, then arm64).
  static Map<String, dynamic>? chooseApkAsset(List<dynamic> assets) {
    final apks = <Map<String, dynamic>>[];
    for (final entry in assets) {
      if (entry is! Map) continue;
      final name = '${entry['name'] ?? ''}';
      if (!name.endsWith('.apk')) continue;
      apks.add(Map<String, dynamic>.from(entry));
    }
    if (apks.isEmpty) return null;
    Map<String, dynamic>? find(String marker) {
      for (final asset in apks) {
        if ('${asset['name']}'.contains(marker)) return asset;
      }
      return null;
    }

    return find('arm64-v8a') ?? find('universal') ?? find('armeabi') ?? apks.first;
  }

  Future<UpdateInfo?> checkForUpdates(String currentVersion, {String channel = 'beta'}) async {
    try {
      final response = await _http.get(
        Uri.parse('https://api.github.com/repos/$repo/releases?per_page=20'),
        headers: const {
          'Accept': 'application/vnd.github.v3+json',
          'User-Agent': 'PRAHA-STREAM-App',
        },
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) return null;

      // Only the Flutter preview's own releases count; the stable 2.x train is
      // a different app build line.
      final candidates = decoded.whereType<Map>().where((release) {
        final tag = '${release['tag_name'] ?? ''}';
        if (!tag.startsWith('flutter-v')) return false;
        return channel == 'beta' || release['prerelease'] != true;
      }).toList();
      if (candidates.isEmpty) return null;

      candidates.sort((a, b) => _parseVersion('${b['tag_name']}').join('.').compareTo(_parseVersion('${a['tag_name']}').join('.')));
      final data = candidates.first;
      final tagName = '${data['tag_name'] ?? ''}';
      final version = tagName.replaceFirst('flutter-v', '');
      final hasUpdate = isNewerVersion(currentVersion, version);
      final asset = chooseApkAsset(data['assets'] is List ? data['assets'] as List : const []);
      final apkUrl = (asset?['browser_download_url'] ?? data['html_url'] ?? '').toString();
      return UpdateInfo(
        hasUpdate: hasUpdate,
        currentVersion: currentVersion,
        latestVersion: version,
        releaseTitle: '${data['name'] ?? 'PRAHA STREAM $version'}',
        releaseNotes: '${data['body'] ?? 'New features and bug fixes in this release.'}',
        apkUrl: apkUrl,
        apkName: '${asset?['name'] ?? 'praha-stream-$version.apk'}',
        htmlUrl: '${data['html_url'] ?? 'https://github.com/$repo/releases'}',
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() => _http.close();
}
