import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/addon.dart';

class DebridException implements Exception {
  final String message;
  const DebridException(this.message);
  @override
  String toString() => message;
}

const Map<String, String> _debridLabels = {
  'realdebrid': 'Real-Debrid',
  'alldebrid': 'AllDebrid',
  'torbox': 'TorBox',
  'premiumize': 'Premiumize',
};

String debridLabel(String provider) => provider == 'none' ? 'Debrid' : (_debridLabels[provider] ?? provider);

final RegExp _videoExt = RegExp(r'\.(mkv|mp4|webm|avi|m4v|mov|ts|m3u8)$', caseSensitive: false);

String? extractInfoHash({String? infoHash, String? url}) {
  if (infoHash != null && RegExp(r'^[a-f0-9]{32,40}$', caseSensitive: false).hasMatch(infoHash.trim())) {
    return infoHash.trim().toLowerCase();
  }
  final match = RegExp(r'xt=urn:btih:([a-f0-9]{32,40}|[a-z2-7]{32})', caseSensitive: false).firstMatch(url ?? '');
  return match?.group(1)?.toLowerCase();
}

String buildMagnetUri({String? url, String? infoHash, String? title}) {
  if ((url ?? '').startsWith('magnet:')) return url!;
  final hash = extractInfoHash(infoHash: infoHash, url: url);
  if (hash == null) return url ?? '';
  final dn = title != null && title.isNotEmpty ? '&dn=${Uri.encodeQueryComponent(title)}' : '';
  return 'magnet:?xt=urn:btih:$hash$dn';
}

bool isMagnetOrTorrent({String? url, String? infoHash}) {
  return (url ?? '').startsWith('magnet:') ||
      ((url ?? '').isEmpty && infoHash != null && infoHash.isNotEmpty) ||
      extractInfoHash(infoHash: infoHash, url: url) != null;
}

/// Largest playable file in a Premiumize directdl response; exposed for tests.
String? selectPremiumizeLink(List<dynamic>? content) {
  final files = <Map<String, dynamic>>[];
  for (final entry in content ?? const []) {
    if (entry is! Map) continue;
    final file = Map<String, dynamic>.from(entry);
    final link = (file['link'] ?? '').toString();
    final path = (file['path'] ?? '').toString();
    if (link.isNotEmpty && _videoExt.hasMatch(path)) files.add(file);
  }
  files.sort((a, b) => ((b['size'] as num?) ?? 0).compareTo((a['size'] as num?) ?? 0));
  return files.isEmpty ? null : (files.first['link'] ?? '').toString();
}

class DebridLinkCache {
  final Map<String, ({String url, int ts})> _entries = {};

  static const int ttlMs = 6 * 60 * 60 * 1000;
  static const int maxEntries = 60;

  String? get(String provider, String infoHash) {
    final entry = _entries['$provider:$infoHash'];
    if (entry == null) return null;
    if (DateTime.now().millisecondsSinceEpoch - entry.ts >= ttlMs) {
      _entries.remove('$provider:$infoHash');
      return null;
    }
    return entry.url;
  }

  void put(String provider, String infoHash, String url) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _entries['$provider:$infoHash'] = (url: url, ts: now);
    final live = _entries.entries.where((entry) => now - entry.value.ts < ttlMs).toList()
      ..sort((a, b) => b.value.ts.compareTo(a.value.ts));
    _entries
      ..clear()
      ..addEntries(live.take(maxEntries));
  }

  Map<String, dynamic> toJson() => {
        for (final entry in _entries.entries) entry.key: {'url': entry.value.url, 'ts': entry.value.ts},
      };

  static DebridLinkCache fromJson(Map<String, dynamic> json) {
    final cache = DebridLinkCache();
    json.forEach((key, value) {
      if (value is Map && value['url'] is String && value['ts'] is num) {
        cache._entries[key] = (url: value['url'] as String, ts: (value['ts'] as num).toInt());
      }
    });
    return cache;
  }
}

/// Port of services/debridService.ts: Real-Debrid, AllDebrid, TorBox and
/// Premiumize resolve a magnet/infoHash into a direct HTTP stream.
class DebridService {
  DebridService({http.Client? httpClient, DebridLinkCache? cache})
      : _http = httpClient ?? http.Client(),
        _cache = cache ?? DebridLinkCache();

  final http.Client _http;
  final DebridLinkCache _cache;

  Future<http.Response> _send(String url, {String method = 'GET', Map<String, String>? headers, String? body}) async {
    final request = http.Request(method, Uri.parse(url));
    if (headers != null) request.headers.addAll(headers);
    if (body != null) request.body = body;
    final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    return http.Response.fromStream(streamed);
  }

  Future<String> _resolveRealDebrid(String magnet, String apiKey, int? fileIdx) async {
    final auth = {'Authorization': 'Bearer ${apiKey.trim()}'};
    final form = {'Content-Type': 'application/x-www-form-urlencoded'};
    final addRes = await _send('https://api.real-debrid.com/rest/1.0/torrents/addMagnet',
        method: 'POST', headers: {...auth, ...form}, body: 'magnet=${Uri.encodeQueryComponent(magnet)}');
    if (addRes.statusCode < 200 || addRes.statusCode >= 300) {
      throw DebridException('Real-Debrid returned HTTP ${addRes.statusCode}. Check your API token.');
    }
    final added = jsonDecode(addRes.body);
    final id = added is Map ? (added['id'] ?? '').toString() : '';
    if (id.isEmpty) throw const DebridException('Real-Debrid did not return a torrent ID.');

    final infoRes = await _send('https://api.real-debrid.com/rest/1.0/torrents/info/$id', headers: auth);
    if (infoRes.statusCode < 200 || infoRes.statusCode >= 300) {
      throw const DebridException('Unable to inspect Real-Debrid torrent files.');
    }
    final info = jsonDecode(infoRes.body);
    final files = <Map<String, dynamic>>[];
    if (info is Map && info['files'] is List) {
      for (final entry in info['files'] as List) {
        if (entry is Map) files.add(Map<String, dynamic>.from(entry));
      }
    }
    final videos = files.where((file) => _videoExt.hasMatch('${file['path'] ?? ''}')).toList();
    Map<String, dynamic>? chosen;
    if (fileIdx != null && fileIdx >= 0 && fileIdx < files.length) {
      chosen = files[fileIdx];
    } else {
      final candidates = videos.isNotEmpty ? videos : files;
      candidates.sort((a, b) => ((b['bytes'] as num?) ?? 0).compareTo((a['bytes'] as num?) ?? 0));
      chosen = candidates.isEmpty ? null : candidates.first;
    }
    final selectIds = chosen != null ? '${chosen['id']}' : 'all';
    await _send('https://api.real-debrid.com/rest/1.0/torrents/selectFiles/$id',
        method: 'POST', headers: {...auth, ...form}, body: 'files=${Uri.encodeQueryComponent(selectIds)}');

    final readyRes = await _send('https://api.real-debrid.com/rest/1.0/torrents/info/$id', headers: auth);
    final readyInfo = jsonDecode(readyRes.body);
    final links = readyInfo is Map && readyInfo['links'] is List ? (readyInfo['links'] as List) : const [];
    if (links.isEmpty) {
      final status = readyInfo is Map ? (readyInfo['status'] ?? 'queued') : 'queued';
      throw DebridException('Torrent is not cached on Real-Debrid yet (status: $status).');
    }
    final unrestrictRes = await _send('https://api.real-debrid.com/rest/1.0/unrestrict/link',
        method: 'POST', headers: {...auth, ...form}, body: 'link=${Uri.encodeQueryComponent('${links.first}')}');
    if (unrestrictRes.statusCode < 200 || unrestrictRes.statusCode >= 300) {
      throw const DebridException('Real-Debrid could not unrestrict the cached link.');
    }
    final unrestricted = jsonDecode(unrestrictRes.body);
    final download = unrestricted is Map ? (unrestricted['download'] ?? '').toString() : '';
    if (download.isEmpty) throw const DebridException('Real-Debrid returned no playable URL.');
    return download;
  }

  Future<String> _resolveAllDebrid(String magnet, String apiKey) async {
    const agent = 'praha-stream';
    final key = Uri.encodeQueryComponent(apiKey.trim());
    final upload = await _send(
      'https://api.alldebrid.com/v4/magnet/upload?agent=$agent&apikey=$key&magnets[]=${Uri.encodeQueryComponent(magnet)}',
    );
    if (upload.statusCode < 200 || upload.statusCode >= 300) {
      throw DebridException('AllDebrid returned HTTP ${upload.statusCode}.');
    }
    final uploaded = jsonDecode(upload.body);
    final magnets = uploaded is Map && uploaded['data'] is Map ? uploaded['data']['magnets'] : null;
    final mag = magnets is List && magnets.isNotEmpty && magnets.first is Map ? Map<String, dynamic>.from(magnets.first) : null;
    final id = mag?['id'];
    if (id == null) throw const DebridException('AllDebrid rejected the magnet link.');

    final statusRes = await _send('https://api.alldebrid.com/v4/magnet/status?agent=$agent&apikey=$key&id=$id');
    final statusJson = jsonDecode(statusRes.body);
    final linkRows = <Map<String, dynamic>>[];
    if (statusJson is Map && statusJson['data'] is Map) {
      final statusMagnets = statusJson['data']['magnets'];
      final links = statusMagnets is Map ? statusMagnets['links'] : null;
      if (links is List) {
        for (final entry in links) {
          if (entry is Map) linkRows.add(Map<String, dynamic>.from(entry));
        }
      }
    }
    if (linkRows.isEmpty) throw const DebridException('This torrent is not cached on AllDebrid yet.');
    linkRows.sort((a, b) => ((b['size'] as num?) ?? 0).compareTo((a['size'] as num?) ?? 0));
    final bestLink = Uri.encodeQueryComponent('${linkRows.first['link']}');

    final unlockRes = await _send('https://api.alldebrid.com/v4/link/unlock?agent=$agent&apikey=$key&link=$bestLink');
    final unlocked = jsonDecode(unlockRes.body);
    final link = unlocked is Map && unlocked['data'] is Map ? unlocked['data']['link'] : null;
    if (link == null) throw const DebridException('AllDebrid could not unlock the stream link.');
    return '$link';
  }

  Future<String> _resolveTorBox(String magnet, String apiKey) async {
    final auth = {'Authorization': 'Bearer ${apiKey.trim()}'};
    final createRes = await _send('https://api.torbox.app/v1/api/torrents/createtorrent',
        method: 'POST',
        headers: {...auth, 'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'magnet=${Uri.encodeQueryComponent(magnet)}');
    if (createRes.statusCode < 200 || createRes.statusCode >= 300) {
      throw DebridException('TorBox returned HTTP ${createRes.statusCode}.');
    }
    final created = jsonDecode(createRes.body);
    final torrentId = created is Map && created['data'] is Map ? created['data']['torrent_id'] : null;
    if (torrentId == null) throw const DebridException('TorBox did not return a torrent ID.');

    final listRes = await _send('https://api.torbox.app/v1/api/torrents/mylist?id=$torrentId&bypass_cache=true', headers: auth);
    final listed = jsonDecode(listRes.body);
    final data = listed is Map && listed['data'] is Map ? listed['data'] : null;
    final files = <Map<String, dynamic>>[];
    if (data != null && data['files'] is List) {
      for (final entry in data['files'] as List) {
        if (entry is Map) files.add(Map<String, dynamic>.from(entry));
      }
    }
    if (data == null || data['download_present'] != true || files.isEmpty) {
      throw const DebridException('This torrent is not cached on TorBox yet.');
    }
    files.sort((a, b) => ((b['size'] as num?) ?? 0).compareTo((a['size'] as num?) ?? 0));
    final dlUrl = 'https://api.torbox.app/v1/api/torrents/requestdl?token=${Uri.encodeQueryComponent(apiKey.trim())}'
        '&torrent_id=$torrentId&file_id=${files.first['id']}';
    final dlRes = await _send(dlUrl, headers: auth);
    final dlJson = jsonDecode(dlRes.body);
    final link = dlJson is Map ? dlJson['data'] : null;
    if (link == null || '$link'.isEmpty) throw const DebridException('TorBox could not generate a direct stream URL.');
    return '$link';
  }

  Future<String> _resolvePremiumize(String magnet, String apiKey) async {
    final response = await _send('https://www.premiumize.me/api/transfer/directdl',
        method: 'POST',
        headers: {'Authorization': 'Bearer ${apiKey.trim()}', 'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'src=${Uri.encodeQueryComponent(magnet)}');
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const DebridException('Premiumize rejected the API key. Check the token in Settings → Debrid.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DebridException('Premiumize returned HTTP ${response.statusCode}.');
    }
    final data = jsonDecode(response.body);
    if (data is Map && data['status'] == 'error') {
      final message = '${data['message'] ?? ''}'.toLowerCase();
      if (message.contains('cache') || message.contains('not found')) {
        throw const DebridException('This torrent is not cached on Premiumize yet.');
      }
      throw DebridException('${data['message'] ?? 'Premiumize could not resolve this torrent.'}');
    }
    final content = data is Map && data['content'] is List ? data['content'] as List : const [];
    final link = selectPremiumizeLink(content);
    if (link == null) throw const DebridException('Premiumize returned no playable video file.');
    return link;
  }

  /// Resolves [stream] through [provider] and returns it with a direct URL.
  Future<StreamSource> resolveStream(StreamSource stream, String provider, String apiKey) async {
    if (provider == 'none' || apiKey.trim().isEmpty) {
      throw const DebridException('Configure Real-Debrid, AllDebrid, Premiumize, or TorBox in Settings → Debrid first.');
    }
    final magnet = buildMagnetUri(url: stream.url, infoHash: stream.infoHash, title: stream.title);
    if (!magnet.startsWith('magnet:')) {
      throw const DebridException('This source does not include a valid magnet or infoHash.');
    }
    final infoHash = RegExp(r'urn:btih:([a-zA-Z0-9]+)', caseSensitive: false).firstMatch(magnet)?.group(1)?.toLowerCase() ?? '';
    final cached = infoHash.isEmpty ? null : _cache.get(provider, infoHash);
    if (cached != null) {
      return _copyWithUrl(stream, cached, '${stream.addonName} · ${debridLabel(provider)} (cached link)');
    }
    final String directUrl;
    switch (provider) {
      case 'realdebrid':
        directUrl = await _resolveRealDebrid(magnet, apiKey, null);
        break;
      case 'alldebrid':
        directUrl = await _resolveAllDebrid(magnet, apiKey);
        break;
      case 'premiumize':
        directUrl = await _resolvePremiumize(magnet, apiKey);
        break;
      default:
        directUrl = await _resolveTorBox(magnet, apiKey);
    }
    if (infoHash.isNotEmpty) _cache.put(provider, infoHash, directUrl);
    return _copyWithUrl(stream, directUrl, '${stream.addonName} · ${debridLabel(provider)}');
  }

  StreamSource _copyWithUrl(StreamSource stream, String url, String label) => StreamSource(
        addonName: label,
        addonId: stream.addonId,
        name: stream.name,
        title: stream.title,
        description: stream.description,
        url: url,
        infoHash: stream.infoHash,
        headers: stream.headers,
        quality: stream.quality,
        format: stream.format,
        seeders: stream.seeders,
        size: stream.size,
        language: stream.language,
        sourceType: 'debrid',
      );

  void dispose() => _http.close();
}
