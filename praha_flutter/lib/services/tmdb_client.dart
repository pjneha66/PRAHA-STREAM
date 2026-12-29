import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/media_item.dart';

class TmdbException implements Exception {
  final String message;
  final int? status;
  const TmdbException(this.message, {this.status});

  @override
  String toString() => message;
}

/// One TMDB collection result (a franchise page TMDB knows by id).
class TmdbCollectionSummary {
  final int id;
  final String title;
  final String? posterUrl;

  const TmdbCollectionSummary({required this.id, required this.title, this.posterUrl});
}

/// A small, typed TMDB v3 client. Both classic API keys (`api_key=…`) and v4
/// read-access tokens (`Authorization: Bearer eyJ…`) are accepted.
class TmdbClient {
  TmdbClient(this.apiKey, {http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const _base = 'https://api.themoviedb.org/3';

  final String apiKey;
  final http.Client _http;

  bool get _isBearer => apiKey.startsWith('eyJ');

  Map<String, String> get _headers => {
        'accept': 'application/json',
        if (_isBearer) 'Authorization': 'Bearer $apiKey',
      };

  Uri _uri(String path, [Map<String, String>? query]) {
    final params = <String, String>{...?query};
    if (!_isBearer) params['api_key'] = apiKey;
    return Uri.parse('$_base$path').replace(queryParameters: params.isEmpty ? null : params);
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    http.Response response;
    try {
      response = await _http.get(_uri(path, query), headers: _headers).timeout(const Duration(seconds: 22));
    } on TimeoutException {
      throw const TmdbException('TMDB took too long to answer. Check your connection and retry.');
    } catch (_) {
      throw const TmdbException('Could not reach TMDB. Check your connection and retry.');
    }
    if (response.statusCode == 401) {
      throw const TmdbException('TMDB rejected that API key (401).', status: 401);
    }
    if (response.statusCode == 429) {
      throw const TmdbException('TMDB rate limit reached. Try again in a moment.', status: 429);
    }
    if (response.statusCode == 404) {
      throw const TmdbException('TMDB has no record for that title.', status: 404);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TmdbException('TMDB request failed (${response.statusCode}).', status: response.statusCode);
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const TmdbException('TMDB returned an unreadable response.');
    }
  }

  /// Throws [TmdbException] when the key is not accepted.
  Future<void> validate() async {
    await _get('/configuration');
  }

  /// A person page: photo, birthday/place and the TMDB combined credits.
  Future<({String name, String? profileUrl, String? birthday, String? placeOfBirth, String? biography, List<MediaItem> credits})?>
      getPerson(int personId) async {
    final json = await _get('/person/$personId', {'append_to_response': 'combined_credits'});
    if (json is! Map) return null;
    final map = Map<String, dynamic>.from(json);
    final name = (map['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    final credits = <MediaItem>[];
    final seen = <String>{};
    final combined = map['combined_credits'];
    if (combined is Map && combined['cast'] is List) {
      for (final entry in combined['cast'] as List) {
        if (entry is! Map) continue;
        final record = Map<String, dynamic>.from(entry);
        final kind = record['media_type'];
        if (kind != 'movie' && kind != 'tv') continue;
        final type = kind == 'tv' ? MediaType.tv : MediaType.movie;
        final mapped = MediaItem.tryFromTmdb(record, typeHint: type);
        if (mapped == null || !seen.add(mapped.key)) continue;
        credits.add(mapped);
        if (credits.length >= 30) break;
      }
    }
    return (
      name: name,
      profileUrl: map['profile_path'] is String && '${map['profile_path']}'.isNotEmpty ? 'https://image.tmdb.org/t/p/w342${map['profile_path']}' : null,
      birthday: map['birthday'] as String?,
      placeOfBirth: map['place_of_birth'] as String?,
      biography: (map['biography'] ?? '').toString().isEmpty ? null : '${map['biography']}',
      credits: credits,
    );
  }

  List<MediaItem> _results(dynamic response, {MediaType? typeHint}) {
    if (response is! Map) return const [];
    final results = response['results'];
    if (results is! List) return const [];
    final items = <MediaItem>[];
    final seen = <String>{};
    for (final entry in results) {
      if (entry is! Map) continue;
      final item = MediaItem.tryFromTmdb(Map<String, dynamic>.from(entry), typeHint: typeHint);
      if (item == null) continue;
      if (!seen.add(item.key)) continue;
      items.add(item);
    }
    return items;
  }

  Future<List<MediaItem>> trending({String window = 'week'}) async =>
      _results(await _get('/trending/all/$window'));

  Future<List<MediaItem>> popularMovies() async =>
      _results(await _get('/movie/popular'), typeHint: MediaType.movie);

  Future<List<MediaItem>> topRatedMovies() async =>
      _results(await _get('/movie/top_rated'), typeHint: MediaType.movie);

  Future<List<MediaItem>> popularTv() async =>
      _results(await _get('/tv/popular'), typeHint: MediaType.tv);

  Future<List<MediaItem>> topRatedTv() async =>
      _results(await _get('/tv/top_rated'), typeHint: MediaType.tv);

  Future<List<MediaItem>> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final response = await _get('/search/multi', {
      'query': trimmed,
      'page': '$page',
      'include_adult': 'false',
    });
    return _results(response);
  }

  Future<List<MediaItem>> discover({
    MediaType type = MediaType.movie,
    List<int> genreIds = const [],
    int page = 1,
  }) async {
    final path = type == MediaType.movie ? '/discover/movie' : '/discover/tv';
    final query = <String, String>{
      'sort_by': 'popularity.desc',
      'page': '$page',
      'include_adult': 'false',
      if (genreIds.isNotEmpty) 'with_genres': genreIds.join(','),
    };
    return _results(await _get(path, query), typeHint: type);
  }

  /// Candidates for Aurora Pick: the best-rated titles (not just the most
  /// popular) with an optional runtime ceiling and genre for movies.
  Future<List<MediaItem>> discoverPick({
    MediaType type = MediaType.movie,
    int? maxRuntime,
    int? genreId,
  }) async {
    final path = type == MediaType.movie ? '/discover/movie' : '/discover/tv';
    final query = <String, String>{
      'sort_by': 'vote_average.desc',
      'vote_count.gte': '300',
      'include_adult': 'false',
      'page': '1',
      if (type == MediaType.movie && maxRuntime != null) 'with_runtime.lte': '$maxRuntime',
      if (genreId != null) 'with_genres': '$genreId',
    };
    final items = _results(await _get(path, query), typeHint: type);
    return items.where((item) => item.posterPath != null && item.voteAverage > 0).toList();
  }

  /// TMDB's collection search (franchises like "Harry Potter Collection").
  Future<List<TmdbCollectionSummary>> searchCollections(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final json = await _get('/search/collection', {
      'query': trimmed,
      'page': '$page',
      'include_adult': 'false',
    });
    if (json is! Map || json['results'] is! List) return const [];
    final out = <TmdbCollectionSummary>[];
    for (final entry in json['results'] as List) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final name = (entry['name'] ?? '').toString().trim();
      if (id is! int || name.isEmpty) continue;
      final poster = entry['poster_path'];
      out.add(TmdbCollectionSummary(
        id: id,
        title: name,
        posterUrl: poster is String && poster.isNotEmpty ? 'https://image.tmdb.org/t/p/w500$poster' : null,
      ));
    }
    return out;
  }

  /// Every film of one TMDB collection, oldest first.
  Future<List<MediaItem>> collectionMovies(int collectionId) async {
    final json = await _get('/collection/$collectionId');
    if (json is! Map || json['parts'] is! List) return const [];
    final items = <MediaItem>[];
    for (final entry in json['parts'] as List) {
      if (entry is! Map) continue;
      final mapped = MediaItem.tryFromTmdb(Map<String, dynamic>.from(entry), typeHint: MediaType.movie);
      if (mapped != null) items.add(mapped);
    }
    items.sort((a, b) => (a.releaseDate ?? '9999').compareTo(b.releaseDate ?? '9999'));
    return items;
  }

  /// Full details for a title, with cast, similar titles and (for series) the
  /// season list — one request thanks to `append_to_response`.
  Future<MediaDetails> details(MediaItem item) async {
    final kind = item.type == MediaType.movie ? 'movie' : 'tv';
    final json = await _get('/$kind/${item.id}', {
      'append_to_response': 'credits,similar,recommendations,external_ids,videos',
    });
    if (json is! Map) {
      throw const TmdbException('TMDB returned an unexpected details payload.');
    }
    final map = Map<String, dynamic>.from(json);
    final full = MediaItem.fromTmdb(map, typeHint: item.type);

    final cast = <CastMember>[];
    final credits = map['credits'];
    if (credits is Map && credits['cast'] is List) {
      for (final entry in (credits['cast'] as List).take(14)) {
        if (entry is! Map) continue;
        final name = entry['name'] as String?;
        if (name == null || name.isEmpty) continue;
        cast.add(CastMember(
          name: name,
          character: (entry['character'] as String?) ?? '',
          profilePath: entry['profile_path'] as String?,
          personId: (entry['id'] as num?)?.toInt(),
        ));
      }
    }

    final similar = <MediaItem>[];
    final seen = <String>{full.key};
    for (final source in [map['similar'], map['recommendations']]) {
      if (source is! Map || source['results'] is! List) continue;
      for (final entry in source['results'] as List) {
        if (entry is! Map) continue;
        final mapped = MediaItem.tryFromTmdb(Map<String, dynamic>.from(entry), typeHint: item.type);
        if (mapped == null) continue;
        if (seen.add(mapped.key)) similar.add(mapped);
      }
    }

    final seasons = <SeasonSummary>[];
    if (map['seasons'] is List) {
      for (final entry in map['seasons'] as List) {
        if (entry is! Map) continue;
        final number = entry['season_number'];
        if (number is! int) continue;
        seasons.add(SeasonSummary(
          seasonNumber: number,
          name: (entry['name'] as String?) ?? 'Season $number',
          episodeCount: entry['episode_count'] is int ? entry['episode_count'] as int : 0,
          posterPath: entry['poster_path'] as String?,
          airDate: entry['air_date'] as String?,
        ));
      }
      seasons.sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    }

    String? trailerKey;
    final videos = map['videos'];
    if (videos is Map && videos['results'] is List) {
      String? fallback;
      for (final entry in videos['results'] as List) {
        if (entry is! Map) continue;
        if (entry['site'] != 'YouTube' || entry['key'] is! String) continue;
        final type = (entry['type'] as String?) ?? '';
        if (type == 'Trailer' && (entry['official'] as bool?) == true) {
          trailerKey = entry['key'] as String;
          break;
        }
        if (type == 'Trailer' || type == 'Teaser') fallback ??= entry['key'] as String;
      }
      trailerKey ??= fallback;
    }

    return MediaDetails(
      item: full,
      cast: cast,
      similar: similar.take(14).toList(),
      seasons: seasons.where((s) => s.seasonNumber > 0).toList(),
      trailerKey: trailerKey,
    );
  }

  Future<List<Episode>> episodes(int tvId, int seasonNumber) async {
    final json = await _get('/tv/$tvId/season/$seasonNumber');
    if (json is! Map || json['episodes'] is! List) return const [];
    final episodes = <Episode>[];
    for (final entry in json['episodes'] as List) {
      if (entry is! Map) continue;
      episodes.add(Episode.fromTmdb(Map<String, dynamic>.from(entry), seasonNumber));
    }
    return episodes;
  }

  Future<List<Genre>> genres(MediaType type) async {
    final kind = type == MediaType.movie ? 'movie' : 'tv';
    final json = await _get('/genre/$kind/list');
    if (json is! Map || json['genres'] is! List) return const [];
    final list = <Genre>[];
    for (final entry in json['genres'] as List) {
      if (entry is! Map) continue;
      final id = entry['id'];
      final name = entry['name'];
      if (id is int && name is String) list.add(Genre(id: id, name: name));
    }
    return list;
  }

  void dispose() => _http.close();
}
