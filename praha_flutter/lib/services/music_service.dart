import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class MusicException implements Exception {
  final String message;
  const MusicException(this.message);

  @override
  String toString() => message;
}

/// One Audius track. Playback streams from Audius's public API, no key needed.
class MusicTrack {
  final String id;
  final String title;
  final String artist;
  final String? artworkUrl;
  final int durationSeconds;
  final String genre;

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.artworkUrl,
    this.durationSeconds = 0,
    this.genre = '',
  });

  String get streamUrl => 'https://api.audius.co/v1/tracks/$id/stream?app_name=${MusicService.appName}';

  String get durationLabel {
    if (durationSeconds <= 0) return '';
    final m = durationSeconds ~/ 60;
    final s = durationSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// Audius: trending, genre browsing and search over its public catalog —
/// full-length tracks, streamed through the same API.
class MusicService {
  MusicService({http.Client? httpClient, this.apiBase = 'https://api.audius.co'})
      : _http = httpClient ?? http.Client();

  static const String appName = 'PRAHA';

  /// The genre chips the screen offers; `null` means all genres.
  static const List<String> genres = [
    'All genres',
    'Electronic',
    'Hip-Hop/Rap',
    'Pop',
    'Rock',
    'Lo-Fi',
    'Ambient',
    'Jazz',
    'R&B/Soul',
    'Classical',
    'House',
    'Techno',
  ];

  final http.Client _http;
  final String apiBase;

  static MusicTrack? mapTrack(Map<String, dynamic> json) {
    final id = (json['id'] ?? json['track_id'] ?? '').toString().trim();
    final title = (json['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) return null;
    if (json['is_streamable'] == false) return null;
    String artist = '';
    final user = json['user'];
    if (user is Map) {
      artist = (user['name'] ?? user['handle'] ?? '').toString().trim();
    }
    if (artist.isEmpty && json['artists'] is List) {
      final artists = <String>[];
      for (final entry in json['artists'] as List) {
        if (entry is Map && entry['name'] != null) artists.add(entry['name'].toString());
      }
      artist = artists.join(', ');
    }
    String? artwork;
    final art = json['artwork'];
    if (art is Map) {
      artwork = (art['480x480'] ?? art['1000x1000'] ?? art['150x150'])?.toString();
    }
    if ((artwork == null || artwork.isEmpty) && json['cover_art'] is String) {
      artwork = json['cover_art'] as String;
    }
    final duration = json['duration'];
    return MusicTrack(
      id: id,
      title: title,
      artist: artist.isEmpty ? 'Audius artist' : artist,
      artworkUrl: artwork != null && artwork.startsWith('http') ? artwork : null,
      durationSeconds: duration is num ? duration.toInt() : 0,
      genre: (json['genre'] ?? '').toString().trim(),
    );
  }

  Future<List<MusicTrack>> _tracks(String path, Map<String, String> query) async {
    final uri = Uri.parse('$apiBase$path').replace(queryParameters: {'app_name': appName, ...query});
    http.Response response;
    try {
      response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 16));
    } on TimeoutException {
      throw const MusicException('Audius took too long to answer.');
    } catch (_) {
      throw const MusicException('Could not reach Audius. Check your connection.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MusicException('Audius answered ${response.statusCode}.');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const MusicException('Audius returned unreadable data.');
    }
    final data = decoded is Map ? decoded['data'] : decoded;
    if (data is! List) return const [];
    final out = <MusicTrack>[];
    for (final entry in data) {
      if (entry is Map) {
        final mapped = mapTrack(Map<String, dynamic>.from(entry));
        if (mapped != null) out.add(mapped);
      }
    }
    return out;
  }

  Future<List<MusicTrack>> trending({String genre = 'All genres', int limit = 30}) {
    return _tracks('/v1/tracks/trending', {
      'limit': '$limit',
      if (genre.isNotEmpty && genre != 'All genres') 'genre': genre,
    });
  }

  Future<List<MusicTrack>> search(String query, {int limit = 30}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return _tracks('/v1/tracks/search', {'query': trimmed, 'limit': '$limit'});
  }

  void dispose() => _http.close();
}
