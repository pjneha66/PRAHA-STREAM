import 'engine_host.dart';
import '../models/media_item.dart';

class AnimeCastMember {
  final String name;
  final String character;
  final String? imageUrl;
  const AnimeCastMember({required this.name, this.character = '', this.imageUrl});
}

class AnimeEpisodeInfo {
  final int id;
  final int season;
  final int episode;
  final String title;
  final String overview;
  final String? still;
  final String? airDate;
  final int? runtime;
  const AnimeEpisodeInfo({
    required this.id,
    required this.season,
    required this.episode,
    required this.title,
    this.overview = '',
    this.still,
    this.airDate,
    this.runtime,
  });

  String get code => 'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';
}

class AnimeSeasonInfo {
  final int seasonNumber;
  final int episodeCount;
  const AnimeSeasonInfo(this.seasonNumber, this.episodeCount);
  String get name => 'Season $seasonNumber';
}

class AnimeCoreDetail {
  final MediaItem item;
  final List<AnimeCastMember> cast;
  final List<MediaItem> recommendations;
  final List<AnimeSeasonInfo> seasons;
  final List<AnimeEpisodeInfo> episodes;
  final String synopsis;
  const AnimeCoreDetail({
    required this.item,
    this.cast = const [],
    this.recommendations = const [],
    this.seasons = const [],
    this.episodes = const [],
    this.synopsis = '',
  });
}

class AnimeBrowseResult {
  final List<MediaItem> items;
  final bool hasMore;
  final int total;
  const AnimeBrowseResult({this.items = const [], this.hasMore = false, this.total = 0});
}

class AnikuraComment {
  final String id;
  final String body;
  final String authorName;
  final String? authorAvatar;
  final String? createdAt;
  final int? likeCount;
  final bool isReply;
  const AnikuraComment({
    required this.id,
    required this.body,
    this.authorName = 'Anikura user',
    this.authorAvatar,
    this.createdAt,
    this.likeCount,
    this.isReply = false,
  });
}

class AnikuraDiscussion {
  final List<AnikuraComment> comments;
  final int total;
  final String? seriesUrl;
  const AnikuraDiscussion({this.comments = const [], this.total = 0, this.seriesUrl});
}

/// AniCore (the unified Kitsu / TVDB / TMDB / AniList / MAL index) and Anikura
/// (episode discussion from MyAnimeList forums, Anikoto and Reanime), through
/// the bundled engine — the same two APIs the app's Anime tab reads.
class AnimeCoreService {
  AnimeCoreService._();

  static List<MediaItem> _mediaList(Object? raw) {
    final out = <MediaItem>[];
    if (raw is! List) return out;
    for (final entry in raw) {
      if (entry is! Map) continue;
      final item = MediaItem.tryFromEngine(Map<String, dynamic>.from(entry));
      if (item != null) out.add(item);
    }
    return out;
  }

  static Future<AnimeBrowseResult> browse({
    int page = 1,
    int perPage = 24,
    String? sort,
    String? search,
    String? format,
    String? status,
    String? season,
    int? seasonYear,
    int? minScore,
  }) async {
    final raw = await EngineHost.instance.run<Object?>(
      'animeBrowse',
      [
        {
          'page': page,
          'perPage': perPage,
          'sort': ?sort,
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          'format': ?format,
          'status': ?status,
          'season': ?season,
          'seasonYear': ?seasonYear,
          'minScore': ?minScore,
        }
      ],
      timeout: const Duration(seconds: 30),
    );
    if (raw is! Map) return const AnimeBrowseResult();
    return AnimeBrowseResult(
      items: _mediaList(raw['items']),
      hasMore: raw['hasMore'] == true,
      total: (raw['total'] as num?)?.toInt() ?? 0,
    );
  }

  static String seasonOf(DateTime date) {
    final month = date.month;
    if (month <= 3) return 'WINTER';
    if (month <= 6) return 'SPRING';
    if (month <= 9) return 'SUMMER';
    return 'FALL';
  }

  static Future<List<MediaItem>> trending({int perPage = 20}) async =>
      (await browse(sort: 'trending', perPage: perPage)).items;

  static Future<List<MediaItem>> topRated({int perPage = 20}) async =>
      (await browse(sort: 'score', perPage: perPage)).items;

  static Future<List<MediaItem>> thisSeason({int perPage = 20}) async {
    final now = DateTime.now();
    return (await browse(season: seasonOf(now), seasonYear: now.year, sort: 'trending', perPage: perPage)).items;
  }

  static Future<List<MediaItem>> airing({int perPage = 20}) async =>
      (await browse(status: 'RELEASING', sort: 'trending', perPage: perPage)).items;

  static Future<List<MediaItem>> movies({int perPage = 20}) async =>
      (await browse(format: 'MOVIE', sort: 'score', perPage: perPage)).items;

  static Future<AnimeBrowseResult> search(String query, {int page = 1, int perPage = 24}) async {
    if (query.trim().isEmpty) return const AnimeBrowseResult();
    return browse(search: query, page: page, perPage: perPage);
  }

  static List<AnimeCastMember> _cast(Object? raw) {
    final out = <AnimeCastMember>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final name = '${entry['name'] ?? 'Unknown'}';
        out.add(AnimeCastMember(
          name: name,
          character: '${entry['character'] ?? ''}',
          imageUrl: entry['profile'] as String?,
        ));
      }
    }
    return out;
  }

  static List<AnimeSeasonInfo> _seasons(Object? raw) {
    final out = <AnimeSeasonInfo>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        out.add(AnimeSeasonInfo(
          (entry['seasonNumber'] as num?)?.toInt() ?? 0,
          (entry['episodeCount'] as num?)?.toInt() ?? 0,
        ));
      }
    }
    return out;
  }

  static Future<List<AnimeEpisodeInfo>> episodes(String slug) async {
    final raw = await EngineHost.instance.run<Object?>(
      'animeEpisodes',
      [slug],
      timeout: const Duration(seconds: 30),
    );
    final out = <AnimeEpisodeInfo>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        out.add(AnimeEpisodeInfo(
          id: (entry['id'] as num?)?.toInt() ?? 0,
          season: (entry['season'] as num?)?.toInt() ?? 1,
          episode: (entry['episode'] as num?)?.toInt() ?? 0,
          title: '${entry['title'] ?? 'Episode'}',
          overview: '${entry['overview'] ?? ''}',
          still: entry['still'] as String?,
          airDate: entry['airDate'] as String?,
          runtime: (entry['runtime'] as num?)?.toInt(),
        ));
      }
    }
    return out;
  }

  /// The full record for one show: enriched fields, cast, recommendations,
  /// seasons and episodes.
  static Future<AnimeCoreDetail> enrich(MediaItem item) async {
    final slug = '${item.anime?['slug'] ?? (item.stremioIdOverride?.startsWith('anicore:') == true ? item.stremioIdOverride!.substring(8) : '')}';
    if (slug.isEmpty) return AnimeCoreDetail(item: item);
    final raw = await EngineHost.instance.run<Object?>(
      'animeEnrich',
      [item.toEngineJson()],
      timeout: const Duration(seconds: 40),
    );
    final enriched = raw is Map ? MediaItem.tryFromEngine(Map<String, dynamic>.from(raw)) ?? item : item;
    List<AnimeEpisodeInfo> eps = const [];
    if (enriched.type == MediaType.tv) {
      try {
        eps = await episodes(slug);
      } catch (_) {
        eps = const [];
      }
    }
    var seasons = <AnimeSeasonInfo>[];
    if (raw is Map) seasons = _seasons(raw['seasons']);
    if (seasons.isEmpty && eps.isNotEmpty) {
      final counts = <int, int>{};
      for (final ep in eps) {
        counts[ep.season] = (counts[ep.season] ?? 0) + 1;
      }
      seasons = [for (final entry in counts.entries) AnimeSeasonInfo(entry.key, entry.value)]
        ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    }
    return AnimeCoreDetail(
      item: enriched,
      cast: raw is Map ? _cast(raw['cast']) : const [],
      recommendations: raw is Map ? _mediaList(raw['recommendations']) : const [],
      seasons: seasons,
      episodes: eps,
      synopsis: enriched.overview,
    );
  }

  /// Finds the AniCore record for a TMDB / Stremio / IMDb title.
  static Future<MediaItem?> findForMedia(MediaItem item) async {
    final raw = await EngineHost.instance.run<Object?>(
      'animeFind',
      [item.toEngineJson()],
      timeout: const Duration(seconds: 45),
    );
    if (raw is Map) return MediaItem.tryFromEngine(Map<String, dynamic>.from(raw));
    return null;
  }

  static Future<Map<String, dynamic>> anikuraIds(MediaItem item) async {
    final raw = await EngineHost.instance.run<Object?>('anikuraIds', [item.toEngineJson()]);
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  static Future<AnikuraDiscussion> comments(Map<String, dynamic> ids, int episode, {String sort = 'top', int limit = 12}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'anikuraComments',
      [ids, episode, {'sort': sort, 'limit': limit}],
      timeout: const Duration(seconds: 25),
    );
    if (raw is! Map) return const AnikuraDiscussion();
    final out = <AnikuraComment>[];
    if (raw['comments'] is List) {
      for (final entry in raw['comments'] as List) {
        if (entry is! Map) continue;
        final author = entry['author'] is Map ? entry['author'] as Map : const {};
        final body = '${entry['body'] ?? ''}'.trim();
        if (body.isEmpty) continue;
        out.add(AnikuraComment(
          id: '${entry['id'] ?? out.length}',
          body: body,
          authorName: '${author['name'] ?? 'Anikura user'}',
          authorAvatar: author['avatar'] as String?,
          createdAt: entry['created_at']?.toString(),
          likeCount: (entry['like_count'] as num?)?.toInt(),
          isReply: entry['parent_id'] != null,
        ));
      }
    }
    final series = raw['series'] is Map ? raw['series'] as Map : const {};
    return AnikuraDiscussion(
      comments: out,
      total: (raw['total'] as num?)?.toInt() ?? out.length,
      seriesUrl: (series['watch_url'] ?? series['url'])?.toString(),
    );
  }
}
