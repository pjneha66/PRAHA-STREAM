import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'native_bridge.dart';

class TorrServerException implements Exception {
  final String message;
  const TorrServerException(this.message);
  @override
  String toString() => message;
}

class TorrFileStat {
  final int id;
  final String path;
  final int length;
  const TorrFileStat({required this.id, required this.path, required this.length});

  static TorrFileStat? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as num?)?.toInt();
    final path = json['path'];
    if (id == null || path is! String) return null;
    return TorrFileStat(id: id, path: path, length: (json['length'] as num?)?.toInt() ?? 0);
  }
}

final RegExp _videoFile = RegExp(r'\.(mp4|mkv|webm|avi|mov|m4v|ts|m2ts|mpg|mpeg|wmv|flv)$', caseSensitive: false);

/// The season and episode a release name asks for, if any.
({int? season, int? episode}) parseTitleSeasonEpisode(String? title) {
  if (title == null || title.isEmpty) return (season: null, episode: null);
  final sxe = RegExp(r'[Ss](\d{1,2})[\s._-]?[Ee](\d{1,3})').firstMatch(title);
  if (sxe != null) {
    return (season: int.tryParse(sxe.group(1)!), episode: int.tryParse(sxe.group(2)!));
  }
  final nxn = RegExp(r'(?<!\d)(\d{1,2})x(\d{1,3})(?!\d)').firstMatch(title);
  if (nxn != null) {
    final season = int.tryParse(nxn.group(1)!);
    final episode = int.tryParse(nxn.group(2)!);
    if (episode != null && episode <= 300) return (season: season, episode: episode);
  }
  final seasonOnly = RegExp(r'season\s*(\d{1,2})', caseSensitive: false).firstMatch(title);
  final episodeOnly = RegExp(r'(?:episode|ep\.?)\s*(\d{1,3})', caseSensitive: false).firstMatch(title);
  if (episodeOnly != null) {
    return (
      season: seasonOnly == null ? null : int.tryParse(seasonOnly.group(1)!),
      episode: int.tryParse(episodeOnly.group(1)!),
    );
  }
  return (season: seasonOnly == null ? null : int.tryParse(seasonOnly.group(1)!), episode: null);
}

String _baseName(String path) => path.split('/').last;

bool _fileLooksLikeEpisode(String fileName, ({int? season, int? episode}) wanted) {
  if (wanted.episode == null) return false;
  final name = fileName.toLowerCase();
  final episode = wanted.episode!;
  final ep = episode.toString().padLeft(2, '0');
  if (wanted.season != null) {
    final season = wanted.season!;
    final s = season.toString().padLeft(2, '0');
    final patterns = [
      RegExp('s$s[\\s._-]?e$ep'),
      RegExp('s$season[\\s._-]?e$episode(?![0-9])'),
      RegExp('(?<![0-9])${season}x${episode.toString().padLeft(2, '0')}(?![0-9])'),
      RegExp('season[ ._-]?$season.*episode[ ._-]?$episode(?![0-9])'),
    ];
    for (final pattern in patterns) {
      if (pattern.hasMatch(name)) return true;
    }
  }
  final epPatterns = [
    RegExp('(?<![a-z0-9])e$ep(?![0-9])'),
    RegExp('(?<![a-z0-9])ep$episode(?![0-9])'),
    RegExp('episode[ ._-]?$episode(?![0-9])'),
    RegExp('\\[${episode.toString().padLeft(3, '0')}\\]'),
    RegExp('[ ._-]$ep(?:[ ._-]|\$)'),
  ];
  for (final pattern in epPatterns) {
    if (pattern.hasMatch(name)) return true;
  }
  return false;
}

/// Picks the file to play inside one TorrServer torrent.
///
/// TorrServer's `index` is **not** the number an addon gives it: `/stream`
/// matches `file_stats[].id`, which TorrServer numbers 1-based in path order.
/// The file is chosen by name and size instead (see the React app's
/// `services/p2p/torrFilePick.ts`).
int? pickTorrServerFileId(
  List<TorrFileStat>? files, {
  String? title,
  int? season,
  int? episode,
  int? fileIdx,
}) {
  final entries = [
    for (final file in files ?? const <TorrFileStat>[])
      if (file.id > 0 && file.path.isNotEmpty) file,
  ];
  if (entries.isEmpty) return null;
  if (entries.length == 1) return entries.first.id;

  final videos = entries.where((file) => _videoFile.hasMatch(file.path)).toList();
  if (videos.isEmpty) return null;

  var wanted = (season: season, episode: episode);
  if (wanted.episode == null) {
    final parsed = parseTitleSeasonEpisode(title);
    if (parsed.episode != null) wanted = parsed;
  }
  if (wanted.episode != null) {
    final matching = videos.where((file) => _fileLooksLikeEpisode(_baseName(file.path), wanted)).toList();
    if (matching.isNotEmpty) {
      return matching.reduce((best, file) => file.length > best.length ? file : best).id;
    }
  }
  return videos.reduce((best, file) => file.length > best.length ? file : best).id;
}

/// The bundled TorrServer process and its REST API (127.0.0.1).
///
/// The native side starts and stops the executable; the REST calls, file pick
/// and stream URL are the same decisions as the full app's
/// `TorrentStreamingService` and `TorrServerClient`.
class TorrServerService {

  static Future<String> _statusJson() async {
    final value = await NativeBridge.invoke('torrStatus');
    return value == null ? '{}' : '$value';
  }

  static Future<({bool running, int port})> status() async {
    try {
      final decoded = jsonDecode(await _statusJson());
      if (decoded is Map) {
        final running = decoded['running'] == true;
        final port = (decoded['port'] as num?)?.toInt() ?? 0;
        return (running: running, port: port);
      }
    } catch (_) {
      // Fall through to the stopped state.
    }
    return (running: false, port: 0);
  }


  static Future<int> ensureRunning() async {
    final current = await status();
    if (current.running && current.port > 0 && await _echo(current.port)) {
      return current.port;
    }
    final value = await NativeBridge.invoke('torrStart', [null]);
    var port = 0;
    try {
      final decoded = jsonDecode(value == null ? '{}' : '$value');
      if (decoded is Map) port = (decoded['port'] as num?)?.toInt() ?? 0;
    } catch (_) {
      // Handled by the wait below.
    }
    if (port <= 0) throw const TorrServerException('TorrServer did not start.');
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    while (DateTime.now().isBefore(deadline)) {
      if (await _echo(port)) return port;
      await Future.delayed(const Duration(milliseconds: 250));
    }
    throw const TorrServerException('TorrServer started but is not answering yet.');
  }

  static Future<bool> _echo(int port) async {
    try {
      final response = await http
          .get(Uri.parse('http://127.0.0.1:$port/echo'))
          .timeout(const Duration(milliseconds: 1500));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await NativeBridge.invoke('torrStop');
    } catch (_) {
      // Already stopped.
    }
  }

  static Future<dynamic> _post(String path, Map<String, dynamic> body, {int timeoutSeconds = 12}) async {
    final port = await ensureRunning();
    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('http://127.0.0.1:$port$path'),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(body),
          )
          .timeout(Duration(seconds: timeoutSeconds));
    } on TimeoutException {
      throw const TorrServerException('TorrServer took too long to answer.');
    } catch (_) {
      throw const TorrServerException('TorrServer is not reachable.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TorrServerException('TorrServer answered ${response.statusCode}.');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static List<TorrFileStat> _filesOf(Map<String, dynamic> info) {
    final raw = info['file_stats'];
    if (raw is! List) return const [];
    return [
      for (final entry in raw)
        if (entry is Map) TorrFileStat.tryFromJson(Map<String, dynamic>.from(entry)),
    ].whereType<TorrFileStat>().toList();
  }

  static Future<Map<String, dynamic>> addTorrent(String link, {String? title}) async {
    final result = await _post('/torrents', {
      'action': 'add',
      'link': link,
      if (title != null && title.isNotEmpty) 'title': title,
      'save_to_db': true,
    });
    if (result is List && result.isNotEmpty && result.first is Map) {
      return Map<String, dynamic>.from(result.first as Map);
    }
    if (result is Map) return Map<String, dynamic>.from(result);
    return <String, dynamic>{};
  }

  static Future<List<TorrFileStat>> waitForFiles(String hash, {int timeoutMs = 15000}) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (true) {
      try {
        final info = await _post('/torrents', {'action': 'get', 'hash': hash}, timeoutSeconds: 4);
        if (info is Map) {
          final files = _filesOf(Map<String, dynamic>.from(info));
          if (files.isNotEmpty) return files;
        }
      } catch (_) {
        // Metadata has not arrived yet.
      }
      if (DateTime.now().isAfter(deadline)) return const [];
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  /// Turns a magnet link or info hash into a playable TorrServer stream URL.
  static Future<({String streamUrl, String infoHash})> resolveStream(
    String linkOrHash, {
    String? title,
    int? season,
    int? episode,
    int? fileIdx,
  }) async {
    final port = await ensureRunning();
    final hashMatch = RegExp(r'urn:btih:([a-zA-Z0-9]+)', caseSensitive: false).firstMatch(linkOrHash) ??
        RegExp(r'^[a-fA-F0-9]{40}$').firstMatch(linkOrHash);
    final infoHash = (hashMatch != null ? (hashMatch.groupCount >= 1 ? hashMatch.group(1) : hashMatch.group(0))! : linkOrHash)
        .toLowerCase();
    final magnet = linkOrHash.startsWith('magnet:')
        ? linkOrHash
        : 'magnet:?xt=urn:btih:$infoHash&dn=${Uri.encodeComponent(title ?? 'PRAHA-Torrent')}';

    var files = <TorrFileStat>[];
    var added = false;
    try {
      final answer = await addTorrent(magnet, title: title ?? 'PRAHA Torrent Stream');
      if (answer.isNotEmpty) {
        added = true;
        files = _filesOf(answer);
      }
    } catch (_) {
      // The stream request initialises the torrent itself if the add failed.
    }
    if (added && files.isEmpty) files = await waitForFiles(infoHash);
    final fileId = pickTorrServerFileId(files, title: title, season: season, episode: episode, fileIdx: fileIdx);
    final index = fileId != null && fileId > 0 ? '&index=$fileId' : '';
    return (
      streamUrl: 'http://127.0.0.1:$port/stream?link=${Uri.encodeComponent(magnet)}$index&play=true',
      infoHash: infoHash,
    );
  }
}
