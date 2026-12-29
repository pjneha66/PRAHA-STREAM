import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AnimeException implements Exception {
  final String message;
  const AnimeException(this.message);

  @override
  String toString() => message;
}

class AnimeItem {
  final int id;
  final int? idMal;
  final String title;
  final String? coverUrl;
  final String? bannerUrl;
  final String description;
  final List<String> genres;
  final double score; // 0-100 AniList average score
  final int? episodes;
  final String? status;
  final String? format;
  final int? year;

  const AnimeItem({
    required this.id,
    this.idMal,
    required this.title,
    this.coverUrl,
    this.bannerUrl,
    this.description = '',
    this.genres = const [],
    this.score = 0,
    this.episodes,
    this.status,
    this.format,
    this.year,
  });

  /// 0-10 like TMDB ratings, so the same RatingPill reads correctly.
  double get rating => score > 0 ? score / 10 : 0;

  bool get isMovie => (format ?? '').toUpperCase() == 'MOVIE';

  String get metaLabel {
    return [
      if (isMovie) 'Movie' else if ((format ?? '').isNotEmpty) _titleCase(format!),
      if (episodes != null && !isMovie) '$episodes episodes',
      if (year != null) '$year',
      if ((status ?? '').isNotEmpty) _titleCase(status!),
    ].join(' · ');
  }

  static String _titleCase(String value) {
    final lower = value.toLowerCase().replaceAll('_', ' ');
    if (lower.isEmpty) return lower;
    return lower.split(' ').map((word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}').join(' ');
  }
}

/// AniList's public GraphQL API (no key) plus Cinemeta's title search, which
/// maps an anime to the IMDb id the Stremio stream addons understand.
class AnimeService {
  AnimeService({http.Client? httpClient, this.endpoint = 'https://graphql.anilist.co'})
      : _http = httpClient ?? http.Client();

  static const String cinemetaBase = 'https://v3-cinemeta.strem.io';

  final http.Client _http;
  final String endpoint;
  DateTime? _lastCall;

  static const _fields =
      'id idMal title { romaji english native } coverImage { extraLarge large } bannerImage '
      'description(asHtml: false) genres averageScore episodes status format seasonYear';

  /// AniList allows ~90 requests a minute; keep ~700 ms between calls.
  Future<void> _pace() async {
    final last = _lastCall;
    if (last != null) {
      final wait = 700 - DateTime.now().difference(last).inMilliseconds;
      if (wait > 0) await Future.delayed(Duration(milliseconds: wait));
    }
    _lastCall = DateTime.now();
  }

  Future<Map<String, dynamic>> _post(String query, Map<String, dynamic> variables) async {
    await _pace();
    http.Response response;
    try {
      response = await _http
          .post(
            Uri.parse(endpoint),
            headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'query': query, 'variables': variables}),
          )
          .timeout(const Duration(seconds: 18));
    } on TimeoutException {
      throw const AnimeException('AniList took too long to answer.');
    } catch (_) {
      throw const AnimeException('Could not reach AniList. Check your connection.');
    }
    if (response.statusCode == 429) {
      throw const AnimeException('AniList rate limit reached. Try again in a moment.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AnimeException('AniList answered ${response.statusCode}.');
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const AnimeException('AniList returned unreadable data.');
    }
    if (decoded is! Map) throw const AnimeException('AniList returned an unexpected answer.');
    if (decoded['errors'] is List && (decoded['errors'] as List).isNotEmpty) {
      final first = (decoded['errors'] as List).first;
      final message = first is Map ? first['message']?.toString() : null;
      throw AnimeException(message ?? 'AniList rejected the request.');
    }
    final data = decoded['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  static String _cleanDescription(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    var value = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    value = value
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
    return value.trim();
  }

  static AnimeItem? mapMedia(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! int) return null;
    final titleMap = json['title'];
    String title = '';
    if (titleMap is Map) {
      title = (titleMap['english'] ?? titleMap['romaji'] ?? titleMap['native'] ?? '').toString().trim();
    }
    if (title.isEmpty) return null;
    final cover = json['coverImage'];
    String? coverUrl;
    if (cover is Map) {
      coverUrl = (cover['extraLarge'] ?? cover['large'])?.toString();
    }
    final genres = <String>[];
    if (json['genres'] is List) {
      genres.addAll((json['genres'] as List).whereType<String>());
    }
    final scoreRaw = json['averageScore'];
    return AnimeItem(
      id: id,
      idMal: json['idMal'] is int ? json['idMal'] as int : null,
      title: title,
      coverUrl: coverUrl != null && coverUrl.startsWith('http') ? coverUrl : null,
      bannerUrl: (json['bannerImage'] is String && (json['bannerImage'] as String).startsWith('http'))
          ? json['bannerImage'] as String
          : null,
      description: _cleanDescription(json['description']?.toString()),
      genres: genres,
      score: scoreRaw is num ? scoreRaw.toDouble() : 0,
      episodes: json['episodes'] is int ? json['episodes'] as int : null,
      status: json['status']?.toString(),
      format: json['format']?.toString(),
      year: json['seasonYear'] is int ? json['seasonYear'] as int : null,
    );
  }

  List<AnimeItem> _pageMedia(Map<String, dynamic> data) {
    final page = data['Page'];
    if (page is! Map || page['media'] is! List) return const [];
    final out = <AnimeItem>[];
    for (final entry in page['media'] as List) {
      if (entry is Map) {
        final mapped = mapMedia(Map<String, dynamic>.from(entry));
        if (mapped != null) out.add(mapped);
      }
    }
    return out;
  }

  Future<List<AnimeItem>> _browse(String sort, int page) async {
    const query = 'query (\$page: Int, \$perPage: Int, \$sort: [MediaSort]) { '
        'Page(page: \$page, perPage: \$perPage) { media(type: ANIME, sort: \$sort, isAdult: false) { $_fields } } }';
    final data = await _post(query, {'page': page, 'perPage': 24, 'sort': [sort]});
    return _pageMedia(data);
  }

  Future<List<AnimeItem>> trending({int page = 1}) => _browse('TRENDING_DESC', page);

  Future<List<AnimeItem>> popular({int page = 1}) => _browse('POPULARITY_DESC', page);

  Future<List<AnimeItem>> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    const gql = 'query (\$search: String, \$page: Int, \$perPage: Int) { '
        'Page(page: \$page, perPage: \$perPage) { media(type: ANIME, search: \$search, isAdult: false) { $_fields } } }';
    final data = await _post(gql, {'search': trimmed, 'page': page, 'perPage': 24});
    return _pageMedia(data);
  }

  Future<AnimeItem?> detail(int id) async {
    const gql = 'query (\$id: Int) { Media(id: \$id, type: ANIME) { $_fields } }';
    final data = await _post(gql, {'id': id});
    final media = data['Media'];
    if (media is! Map) return null;
    return mapMedia(Map<String, dynamic>.from(media));
  }

  /// Finds the IMDb id for an anime title through Cinemeta's public search,
  /// trying the catalog kind the format implies first. Returns null when no
  /// confident match exists, so the caller can fall back to the AniList id.
  Future<String?> cinemetaIdFor(String title, {int? year, bool preferMovie = false}) async {
    final kinds = preferMovie ? const ['movie', 'series'] : const ['series', 'movie'];
    final wanted = _normalize(title);
    if (wanted.isEmpty) return null;
    for (final kind in kinds) {
      try {
        final uri = Uri.parse('$cinemetaBase/catalog/$kind/top/search=${Uri.encodeComponent(title)}.json');
        final response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 12));
        if (response.statusCode < 200 || response.statusCode >= 300) continue;
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        final metas = decoded is Map ? decoded['metas'] : null;
        if (metas is! List) continue;
        String? containsMatch;
        for (final meta in metas) {
          if (meta is! Map) continue;
          final id = (meta['id'] ?? '').toString().trim();
          final name = _normalize((meta['name'] ?? meta['title'] ?? '').toString());
          if (id.isEmpty || name.isEmpty) continue;
          final info = (meta['releaseInfo'] ?? '').toString();
          final matchesYear = year == null || info.contains('$year');
          if (name == wanted && matchesYear) return id;
          if (name == wanted && containsMatch == null) containsMatch = id;
          if (containsMatch == null && (name.contains(wanted) || wanted.contains(name)) && matchesYear) {
            containsMatch = id;
          }
        }
        if (containsMatch != null) return containsMatch;
      } catch (_) {
        // Try the next kind.
      }
    }
    return null;
  }

  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  void dispose() => _http.close();
}
