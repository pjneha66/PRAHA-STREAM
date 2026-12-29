import 'dart:convert';

import 'package:http/http.dart' as http;

/// Port of services/mdblist.ts: MDBList ratings and watchlist sync.
class MdbListRating {
  final String source;
  final double value;
  final bool certified;

  const MdbListRating({required this.source, required this.value, this.certified = false});
}

const Map<String, String> mdbListSourceLabels = {
  'imdb': 'IMDb', 'tmdb': 'TMDB', 'trakt': 'Trakt', 'tomatoes': 'RT', 'audience': 'Popcorn',
  'metacritic': 'MC', 'letterboxd': 'LB', 'mal': 'MAL',
};

const Map<String, double> _sourceMax = {
  'imdb': 10, 'mal': 10, 'letterboxd': 5, 'tmdb': 100, 'trakt': 100,
  'tomatoes': 100, 'audience': 100, 'metacritic': 100,
};

const Map<String, String> _sourceAliases = {
  'imdb': 'imdb', 'tmdb': 'tmdb', 'trakt': 'trakt', 'tomatoes': 'tomatoes', 'audience': 'audience',
  'popcorn': 'audience', 'tomatoesaudience': 'audience', 'metacritic': 'metacritic',
  'letterboxd': 'letterboxd', 'myanimelist': 'mal', 'mal': 'mal',
};

String? _keywordName(dynamic value) {
  if (value is String) return value.substring(value.lastIndexOf('.') + 1);
  if (value is Map && value['name'] is String) {
    final name = value['name'] as String;
    return name.substring(name.lastIndexOf('.') + 1);
  }
  return null;
}

List<MdbListRating> parseMdbListRatings(dynamic payload) {
  if (payload is! Map) return const [];
  final ratings = payload['ratings'] is List ? payload['ratings'] as List : const [];
  final keywords = <String>{};
  if (payload['keywords'] is List) {
    for (final entry in payload['keywords'] as List) {
      final name = _keywordName(entry);
      if (name != null) keywords.add(name);
    }
  }
  final result = <MdbListRating>[];
  for (final entry in ratings) {
    if (entry is! Map) continue;
    final source = entry['source'] is String ? _sourceAliases[entry['source']] : null;
    if (source == null) continue;
    final value = entry['value'];
    if (value is! num || !value.isFinite || value < 0) continue;
    final score = entry['score'] is num ? (entry['score'] as num).toDouble() : null;
    final normalized = source == 'letterboxd' && score != null ? score / 20 : value.toDouble();
    if (normalized > (_sourceMax[source] ?? 100)) continue;
    if (result.any((rating) => rating.source == source)) continue;
    result.add(MdbListRating(
      source: source,
      value: normalized,
      certified: source == 'tomatoes'
          ? keywords.contains('certified-fresh')
          : source == 'audience'
              ? keywords.contains('certified-hot')
              : false,
    ));
  }
  return result;
}

String formatMdbListRating(MdbListRating rating) {
  return (_sourceMax[rating.source] ?? 100) == 100
      ? '${rating.value.round()}%'
      : rating.value.toStringAsFixed(1);
}

class MdbListService {
  MdbListService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, List<MdbListRating>> _cache = {};

  Future<List<MdbListRating>> fetchRatings(String apiKey, String mediaType, String imdbId) async {
    final key = apiKey.trim();
    final id = imdbId.trim();
    if (key.isEmpty || id.isEmpty) return const [];
    final cacheKey = '$key|$mediaType|$id';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;
    try {
      final uri = Uri.parse(
        'https://api.mdblist.com/imdb/$mediaType/${Uri.encodeComponent(id)}/'
        '?apikey=${Uri.encodeComponent(key)}&append_to_response=keyword',
      );
      final response = await _http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) return const [];
      final parsed = parseMdbListRatings(jsonDecode(utf8.decode(response.bodyBytes)));
      if (_cache.length >= 200) _cache.clear();
      _cache[cacheKey] = parsed;
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Mirrors a local watchlist toggle into MDBList; returns added/removed/skipped/failed.
  Future<String> syncWatchlist(String apiKey, {String? imdbId, int? tmdbId, required bool isMovie, required bool add}) async {
    final key = apiKey.trim();
    if (key.isEmpty) return 'skipped';
    final ids = <String, dynamic>{
      if (imdbId != null && imdbId.isNotEmpty) 'imdb': imdbId,
      'tmdb': ?tmdbId,
    };
    if (ids.isEmpty) return 'skipped';
    final bucket = isMovie ? 'movies' : 'shows';
    final action = add ? 'add' : 'remove';
    try {
      final response = await _http
          .post(
            Uri.parse('https://api.mdblist.com/watchlist/items/$action?apikey=${Uri.encodeComponent(key)}'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              bucket: [
                {'ids': ids}
              ]
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return 'failed';
      return add ? 'added' : 'removed';
    } catch (_) {
      return 'failed';
    }
  }

  void dispose() => _http.close();
}
