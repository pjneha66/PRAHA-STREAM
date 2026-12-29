import 'package:flutter/foundation.dart';

enum MediaType { movie, tv }

/// A title displayed anywhere in the app, mapped from TMDB's JSON shapes into
/// one model so movies and series travel through the same UI.
@immutable
class MediaItem {
  final int id;
  final MediaType type;
  final String title;
  final String overview;
  final String? posterPath;
  final String? backdropPath;
  final String? releaseDate;
  final double voteAverage;
  final int voteCount;
  final List<String> genres;
  final List<int> genreIds;
  final int? runtime;
  final int? numberOfSeasons;
  final String? imdbId;
  final String? tagline;
  final String? status;

  /// Full image URLs for titles that did not come from TMDB (Stremio catalog
  /// metas carry their own poster/background links).
  final String? posterUrlOverride;
  final String? backdropUrlOverride;

  /// The Stremio type the catalog listed this under (`movie`, `series`,
  /// `shorts`…), used verbatim when asking addons for streams.
  final String? streamTypeOverride;

  /// The addon's own id (`tt0133093`, `kitsu:7442`, …) when this came from a
  /// Stremio catalog, so stream requests address exactly what was listed.
  final String? stremioIdOverride;

  /// The source that listed this title, for the engine-backed sources
  /// (`anicore`, `sora`, `skystream`, `zangetsu`, `anymex`, `rule-scraper`).
  final String? source;

  /// An extension's key and its own id for this title, so its streams can be
  /// asked for by id instead of a search.
  final String? providerId;
  final String? providerMediaId;

  /// AniCore ids for the title (slug, malId, anilistId, anikuraId…).
  final Map<String, dynamic>? anime;

  /// The rule-scraper payload a JSON-rule title carries to the source list.
  final Map<String, dynamic>? rule;

  const MediaItem({
    required this.id,
    required this.type,
    required this.title,
    required this.overview,
    this.posterPath,
    this.backdropPath,
    this.releaseDate,
    this.voteAverage = 0,
    this.voteCount = 0,
    this.genres = const [],
    this.genreIds = const [],
    this.runtime,
    this.numberOfSeasons,
    this.imdbId,
    this.tagline,
    this.status,
    this.posterUrlOverride,
    this.backdropUrlOverride,
    this.streamTypeOverride,
    this.stremioIdOverride,
    this.source,
    this.providerId,
    this.providerMediaId,
    this.anime,
    this.rule,
  });

  static const _imageBase = 'https://image.tmdb.org/t/p';

  String get posterUrl {
    if (posterUrlOverride != null && posterUrlOverride!.isNotEmpty) return posterUrlOverride!;
    return posterPath == null || posterPath!.isEmpty ? '' : '$_imageBase/w500$posterPath';
  }

  String get backdropUrl {
    if (backdropUrlOverride != null && backdropUrlOverride!.isNotEmpty) return backdropUrlOverride!;
    return backdropPath == null || backdropPath!.isEmpty ? '' : '$_imageBase/w1280$backdropPath';
  }

  String get profileStillUrl => posterUrl;

  String get year {
    final date = releaseDate ?? '';
    return date.length >= 4 ? date.substring(0, 4) : '';
  }

  String get typeLabel => type == MediaType.movie ? 'Movie' : (type == MediaType.tv ? 'Series' : 'Short');

  /// Stremio addons address films by IMDb id when they have one; TMDB ids are
  /// passed through as `tmdb:<id>` so addons that understand them still answer.
  String get stremioType => streamTypeOverride ?? (type == MediaType.movie ? 'movie' : 'series');
  String get stremioId => stremioIdOverride ?? imdbId ?? 'tmdb:$id';

  String get key => stremioIdOverride != null
      ? 'stremio:${type == MediaType.movie ? 'movie' : 'tv'}:$stremioIdOverride'
      : '${type == MediaType.movie ? 'movie' : 'tv'}:$id';

  String get runtimeLabel {
    final minutes = runtime;
    if (minutes == null || minutes <= 0) return '';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  String get ratingLabel => voteAverage > 0 ? voteAverage.toStringAsFixed(1) : '—';

  MediaItem copyWith({
    String? title,
    String? overview,
    String? posterPath,
    String? backdropPath,
    String? releaseDate,
    double? voteAverage,
    int? voteCount,
    List<String>? genres,
    List<int>? genreIds,
    int? runtime,
    int? numberOfSeasons,
    String? imdbId,
    String? tagline,
    String? status,
    String? posterUrlOverride,
    String? backdropUrlOverride,
    String? streamTypeOverride,
    String? stremioIdOverride,
    String? source,
    String? providerId,
    String? providerMediaId,
    Map<String, dynamic>? anime,
    Map<String, dynamic>? rule,
  }) {
    return MediaItem(
      id: id,
      type: type,
      title: title ?? this.title,
      overview: overview ?? this.overview,
      posterPath: posterPath ?? this.posterPath,
      backdropPath: backdropPath ?? this.backdropPath,
      releaseDate: releaseDate ?? this.releaseDate,
      voteAverage: voteAverage ?? this.voteAverage,
      voteCount: voteCount ?? this.voteCount,
      genres: genres ?? this.genres,
      genreIds: genreIds ?? this.genreIds,
      runtime: runtime ?? this.runtime,
      numberOfSeasons: numberOfSeasons ?? this.numberOfSeasons,
      imdbId: imdbId ?? this.imdbId,
      tagline: tagline ?? this.tagline,
      status: status ?? this.status,
      posterUrlOverride: posterUrlOverride ?? this.posterUrlOverride,
      backdropUrlOverride: backdropUrlOverride ?? this.backdropUrlOverride,
      streamTypeOverride: streamTypeOverride ?? this.streamTypeOverride,
      stremioIdOverride: stremioIdOverride ?? this.stremioIdOverride,
      source: source ?? this.source,
      providerId: providerId ?? this.providerId,
      providerMediaId: providerMediaId ?? this.providerMediaId,
      anime: anime ?? this.anime,
      rule: rule ?? this.rule,
    );
  }

  /// One title from an engine's MediaItem shape (AniCore, an ecosystem
  /// extension or a rule scraper): the same fields, mapped onto this model.
  static MediaItem? tryFromEngine(Map<String, dynamic> json) {
    final rawId = (json['id'] ?? '').toString().trim();
    final title = (json['title'] ?? '').toString().trim();
    if (rawId.isEmpty || title.isEmpty) return null;
    final type = (json['type'] ?? 'movie').toString() == 'series' ? MediaType.tv : MediaType.movie;
    final tmdb = int.tryParse('${json['tmdbId'] ?? ''}') ?? 0;
    var hash = 0;
    for (final unit in rawId.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final ratingRaw = json['rating'];
    final rating = ratingRaw is num ? ratingRaw.toDouble() : double.tryParse('${ratingRaw ?? ''}') ?? 0;
    return MediaItem(
      id: tmdb > 0 ? tmdb : (hash == 0 ? title.length : hash),
      type: type,
      title: title,
      overview: (json['overview'] ?? '').toString().trim(),
      posterUrlOverride: (json['poster'] ?? '').toString(),
      backdropUrlOverride: (json['backdrop'] ?? '').toString(),
      releaseDate: json['year']?.toString(),
      voteAverage: rating > 10 ? rating / 10 : rating,
      genres: (json['genres'] as List?)?.whereType<String>().toList() ?? const [],
      runtime: _parseRuntimeMinutes(json['runtime']),
      imdbId: (json['imdbId'] ?? '').toString().isEmpty ? null : json['imdbId'].toString(),
      streamTypeOverride: type == MediaType.movie ? 'movie' : 'series',
      stremioIdOverride: rawId,
      source: json['source']?.toString(),
      providerId: json['providerId']?.toString() ?? json['providerKey']?.toString(),
      providerMediaId: json['providerMediaId']?.toString(),
      anime: json['anime'] is Map ? Map<String, dynamic>.from(json['anime'] as Map) : null,
      rule: json['ruleScraper'] is Map ? Map<String, dynamic>.from(json['ruleScraper'] as Map) : null,
    );
  }

  static int? _parseRuntimeMinutes(Object? raw) {
    if (raw is num) return raw.toInt();
    final text = '${raw ?? ''}'.trim();
    if (text.isEmpty) return null;
    final hours = RegExp(r'(\d+)\s*h').firstMatch(text);
    final minutes = RegExp(r'(\d+)\s*m').firstMatch(text);
    final total = (int.tryParse(hours?.group(1) ?? '') ?? 0) * 60 + (int.tryParse(minutes?.group(1) ?? '') ?? 0);
    return total > 0 ? total : int.tryParse(text);
  }

  /// The same title in the engines' MediaItem shape, for the AniCore and IMDx
  /// calls that take one (enrichment, Anikura ids, matching).
  Map<String, dynamic> toEngineJson() => {
        'id': stremioIdOverride ?? (source == 'anicore' && anime?['slug'] != null ? 'anicore:${anime!['slug']}' : '$id'),
        if (id > 0 && (source == null || source == 'anicore')) 'tmdbId': id,
        if (imdbId != null && imdbId!.isNotEmpty) 'imdbId': imdbId,
        'type': type == MediaType.movie ? 'movie' : 'series',
        'title': title,
        'overview': overview,
        'poster': posterUrl,
        'backdrop': backdropUrl,
        if (year.isNotEmpty) 'year': year,
        if (voteAverage > 0) 'rating': voteAverage,
        'genres': genres,
        if (source != null) 'source': source,
        if (providerId != null) 'providerId': providerId,
        if (providerMediaId != null) 'providerMediaId': providerMediaId,
        if (anime != null) 'anime': anime,
      };

  /// Maps one Stremio catalog meta into the same model the TMDB screens use.
  /// Titles from addons keep their own id and image URLs untouched.
  static MediaItem? tryFromStremio(Map<String, dynamic> json, {required String streamType}) {
    final rawId = (json['id'] ?? '').toString().trim();
    final title = ((json['name'] ?? json['title']) ?? '').toString().trim();
    if (rawId.isEmpty || title.isEmpty) return null;
    var hash = 0;
    for (final unit in rawId.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final type = streamType == 'movie' ? MediaType.movie : MediaType.tv;
    final poster = json['poster']?.toString().trim();
    final backdrop = (json['background'] ?? json['backdrop'])?.toString().trim();
    final releaseInfo = (json['releaseInfo'] ?? json['release_info'] ?? '').toString();
    final yearMatch = RegExp(r'\d{4}').firstMatch(releaseInfo);
    final genres = <String>[];
    if (json['genres'] is List) {
      for (final genre in json['genres'] as List) {
        if (genre is String && genre.trim().isNotEmpty) genres.add(genre.trim());
      }
    }
    double rating = 0;
    final rawRating = json['imdbRating'] ?? json['rating'];
    if (rawRating is num) rating = rawRating.toDouble();
    if (rawRating is String) rating = double.tryParse(rawRating) ?? 0;
    if (rating > 10) rating = rating / 10; // Stremio metas sometimes send 0-100
    return MediaItem(
      id: hash == 0 ? title.length : hash,
      type: type,
      title: title,
      overview: (json['description'] ?? '').toString().trim(),
      posterUrlOverride: poster != null && poster.startsWith('http') ? poster : null,
      backdropUrlOverride: backdrop != null && backdrop.startsWith('http') ? backdrop : null,
      releaseDate: yearMatch?.group(0),
      voteAverage: rating,
      genres: genres,
      streamTypeOverride: streamType,
      stremioIdOverride: rawId,
    );
  }

  static int _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  static double _double(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }

  /// Maps one TMDB result (from trending, search, discover, similar…) to a
  /// [MediaItem]. `person` results from multi-search are skipped by returning
  /// null; everything else becomes a movie or a series.
  static MediaItem? tryFromTmdb(Map<String, dynamic> json, {MediaType? typeHint}) {
    final rawType = (json['media_type'] as String?) ?? typeHint?.name;
    if (rawType != null && rawType != 'movie' && rawType != 'tv') return null;
    final type = rawType == null
        ? (json.containsKey('first_air_date') || json['name'] != null ? MediaType.tv : MediaType.movie)
        : (rawType == 'tv' ? MediaType.tv : MediaType.movie);
    final id = _int(json['id']);
    final title = ((type == MediaType.movie ? json['title'] : json['name']) as String?)?.trim();
    if (id == 0 || title == null || title.isEmpty) return null;
    final date = (type == MediaType.movie ? json['release_date'] : json['first_air_date']) as String?;
    final genreIds = <int>[];
    if (json['genre_ids'] is List) {
      for (final entry in json['genre_ids'] as List) {
        genreIds.add(_int(entry));
      }
    }
    final genres = <String>[];
    if (json['genres'] is List) {
      for (final entry in json['genres'] as List) {
        if (entry is Map && entry['name'] is String) genres.add(entry['name'] as String);
      }
    }
    final runtimeValue = json['runtime'] ?? (json['episode_run_time'] is List && (json['episode_run_time'] as List).isNotEmpty ? (json['episode_run_time'] as List).first : null);
    final imdb = (json['imdb_id'] as String?) ?? ((json['external_ids'] is Map) ? json['external_ids']['imdb_id'] as String? : null);
    return MediaItem(
      id: id,
      type: type,
      title: title,
      overview: ((json['overview'] as String?) ?? '').trim(),
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      releaseDate: date,
      voteAverage: _double(json['vote_average']),
      voteCount: _int(json['vote_count']),
      genres: genres,
      genreIds: genreIds,
      runtime: runtimeValue == null ? null : _int(runtimeValue),
      numberOfSeasons: json['number_of_seasons'] == null ? null : _int(json['number_of_seasons']),
      imdbId: imdb,
      tagline: json['tagline'] as String?,
      status: json['status'] as String?,
    );
  }

  static MediaItem fromTmdb(Map<String, dynamic> json, {MediaType? typeHint}) {
    final item = tryFromTmdb(json, typeHint: typeHint);
    if (item == null) {
      throw const FormatException('TMDB result is missing an id or title.');
    }
    return item;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'overview': overview,
        'poster_path': posterPath,
        'backdrop_path': backdropPath,
        'release_date': releaseDate,
        'vote_average': voteAverage,
        'vote_count': voteCount,
        'genres': genres,
        'genre_ids': genreIds,
        'runtime': runtime,
        'number_of_seasons': numberOfSeasons,
        'imdb_id': imdbId,
        'tagline': tagline,
        'status': status,
        'poster_url': posterUrlOverride,
        'backdrop_url': backdropUrlOverride,
        'stream_type': streamTypeOverride,
        'stremio_id': stremioIdOverride,
        if (source != null) 'source': source,
        if (providerId != null) 'provider_id': providerId,
        if (providerMediaId != null) 'provider_media_id': providerMediaId,
        if (anime != null) 'anime': anime,
        if (rule != null) 'rule': rule,
      };

  static MediaItem fromJson(Map<String, dynamic> json) => MediaItem(
        id: _int(json['id']),
        type: json['type'] == 'tv' ? MediaType.tv : MediaType.movie,
        title: (json['title'] as String?) ?? '',
        overview: (json['overview'] as String?) ?? '',
        posterPath: json['poster_path'] as String?,
        backdropPath: json['backdrop_path'] as String?,
        releaseDate: json['release_date'] as String?,
        voteAverage: _double(json['vote_average']),
        voteCount: _int(json['vote_count']),
        genres: (json['genres'] as List?)?.whereType<String>().toList() ?? const [],
        genreIds: (json['genre_ids'] as List?)?.map(_int).toList() ?? const [],
        runtime: json['runtime'] == null ? null : _int(json['runtime']),
        numberOfSeasons: json['number_of_seasons'] == null ? null : _int(json['number_of_seasons']),
        imdbId: json['imdb_id'] as String?,
        tagline: json['tagline'] as String?,
        status: json['status'] as String?,
        posterUrlOverride: json['poster_url'] as String?,
        backdropUrlOverride: json['backdrop_url'] as String?,
        streamTypeOverride: json['stream_type'] as String?,
        stremioIdOverride: json['stremio_id'] as String?,
        source: json['source'] as String?,
        providerId: json['provider_id'] as String?,
        providerMediaId: json['provider_media_id'] as String?,
        anime: json['anime'] is Map ? Map<String, dynamic>.from(json['anime'] as Map) : null,
        rule: json['rule'] is Map ? Map<String, dynamic>.from(json['rule'] as Map) : null,
      );

  @override
  bool operator ==(Object other) => other is MediaItem && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// One episode of a series season.
@immutable
class Episode {
  final int seasonNumber;
  final int episodeNumber;
  final String name;
  final String overview;
  final String? stillPath;
  final String? airDate;
  final int? runtime;
  final double voteAverage;

  const Episode({
    required this.seasonNumber,
    required this.episodeNumber,
    required this.name,
    required this.overview,
    this.stillPath,
    this.airDate,
    this.runtime,
    this.voteAverage = 0,
  });

  String get stillUrl => stillPath == null || stillPath!.isEmpty ? '' : 'https://image.tmdb.org/t/p/w500$stillPath';

  String get code => 'S${seasonNumber.toString().padLeft(2, '0')} · E${episodeNumber.toString().padLeft(2, '0')}';

  String get runtimeLabel {
    final minutes = runtime;
    if (minutes == null || minutes <= 0) return '';
    return '${minutes}m';
  }

  static Episode fromTmdb(Map<String, dynamic> json, int seasonNumber) => Episode(
        seasonNumber: json['season_number'] is int ? json['season_number'] as int : seasonNumber,
        episodeNumber: json['episode_number'] is int ? json['episode_number'] as int : 0,
        name: (json['name'] as String?) ?? 'Episode',
        overview: ((json['overview'] as String?) ?? '').trim(),
        stillPath: json['still_path'] as String?,
        airDate: json['air_date'] as String?,
        runtime: json['runtime'] is int ? json['runtime'] as int : null,
        voteAverage: json['vote_average'] is num ? (json['vote_average'] as num).toDouble() : 0,
      );
}

@immutable
class CastMember {
  final String name;
  final String character;
  final String? profilePath;
  final int? personId;

  const CastMember({required this.name, required this.character, this.profilePath, this.personId});

  String get profileUrl =>
      profilePath == null || profilePath!.isEmpty ? '' : 'https://image.tmdb.org/t/p/w185$profilePath';
}

@immutable
class SeasonSummary {
  final int seasonNumber;
  final String name;
  final int episodeCount;
  final String? posterPath;
  final String? airDate;

  const SeasonSummary({
    required this.seasonNumber,
    required this.name,
    required this.episodeCount,
    this.posterPath,
    this.airDate,
  });

  String get posterUrl =>
      posterPath == null || posterPath!.isEmpty ? '' : 'https://image.tmdb.org/t/p/w342$posterPath';
}

@immutable
class MediaDetails {
  final MediaItem item;
  final List<CastMember> cast;
  final List<MediaItem> similar;
  final List<SeasonSummary> seasons;
  final String? trailerKey;

  const MediaDetails({
    required this.item,
    this.cast = const [],
    this.similar = const [],
    this.seasons = const [],
    this.trailerKey,
  });
}

@immutable
class Genre {
  final int id;
  final String name;

  const Genre({required this.id, required this.name});
}

/// A positive watch time recorded by the player so the Library tab can offer a
/// resume card. `progress` is 0..1.
@immutable
class WatchProgress {
  final MediaItem media;
  final double position;
  final double duration;
  final int updatedAt;
  final String? episodeLabel;

  const WatchProgress({
    required this.media,
    required this.position,
    required this.duration,
    required this.updatedAt,
    this.episodeLabel,
  });

  double get progress => duration <= 0 ? 0 : (position / duration).clamp(0.0, 1.0);

  String get remainingLabel {
    final left = (duration - position).clamp(0, double.infinity).round();
    if (left <= 0) return '';
    final m = left ~/ 60;
    final s = left % 60;
    return m > 0 ? '${m}m left' : '${s}s left';
  }

  Map<String, dynamic> toJson() => {
        'media': media.toJson(),
        'position': position,
        'duration': duration,
        'updated_at': updatedAt,
        'episode_label': episodeLabel,
      };

  static WatchProgress? tryFromJson(Map<String, dynamic> json) {
    final mediaJson = json['media'];
    if (mediaJson is! Map) return null;
    final media = MediaItem.fromJson(Map<String, dynamic>.from(mediaJson));
    if (media.title.isEmpty) return null;
    return WatchProgress(
      media: media,
      position: (json['position'] as num?)?.toDouble() ?? 0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
      episodeLabel: json['episode_label'] as String?,
    );
  }
}
