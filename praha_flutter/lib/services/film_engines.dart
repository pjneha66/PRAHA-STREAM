import '../models/addon.dart';
import 'engine_host.dart';

/// One VyseTV-style film/TV scraper, as the bundled engine describes it.
class FilmSourceInfo {
  final String id;
  final String name;
  final String note;
  final bool filmsOnly;
  final bool showsOnly;
  final bool animeOnly;
  final int timeoutMs;

  const FilmSourceInfo({
    required this.id,
    required this.name,
    required this.note,
    this.filmsOnly = false,
    this.showsOnly = false,
    this.animeOnly = false,
    this.timeoutMs = 0,
  });

  static FilmSourceInfo? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final name = (json['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) return null;
    return FilmSourceInfo(
      id: id,
      name: name,
      note: (json['note'] ?? '').toString(),
      filmsOnly: json['filmsOnly'] == true,
      showsOnly: json['showsOnly'] == true,
      animeOnly: json['animeOnly'] == true,
      timeoutMs: (json['timeoutMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class ScrapeFailure {
  final String source;
  final String message;

  const ScrapeFailure(this.source, this.message);
}

class FilmScrapeResult {
  final List<StreamSource> streams;
  final List<ScrapeFailure> failures;

  const FilmScrapeResult({required this.streams, required this.failures});
}

/// What the scrapers look up: a film, or one episode of a show.
class FilmQuery {
  final String id;
  final String title;
  final String? year;
  final String? imdbId;
  final int? season;
  final int? episode;
  final bool anime;

  const FilmQuery({
    required this.id,
    required this.title,
    this.year,
    this.imdbId,
    this.season,
    this.episode,
    this.anime = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (year != null) 'year': year,
        if (imdbId != null) 'imdbId': imdbId,
        if (season != null) 'season': season,
        if (episode != null) 'episode': episode,
        if (anime) 'anime': true,
      };
}

/// The VyseTV film/series scrapers, PlayTorrio's embed scrapers and the embed
/// presets — run in the shared JS engine sandbox in one ordered list.
class FilmEngines {
  FilmEngines._();

  static List<FilmSourceInfo>? _sourcesCache;

  static Future<List<FilmSourceInfo>> sources() async {
    final cached = _sourcesCache;
    if (cached != null) return cached;
    final raw = await EngineHost.instance.run<List<Object?>>('filmSources', const []);
    final out = <FilmSourceInfo>[];
    for (final entry in raw) {
      if (entry is Map) {
        final parsed = FilmSourceInfo.tryFromJson(Map<String, dynamic>.from(entry));
        if (parsed != null) out.add(parsed);
      }
    }
    _sourcesCache = out;
    return out;
  }

  static Future<FilmScrapeResult> scrape({
    required FilmQuery query,
    String? tmdbKey,
    List<String>? enabledIds,
    int timeoutMs = 9000,
  }) async {
    final raw = await EngineHost.instance.run<Map<Object?, Object?>>(
      'filmScrape',
      [query.toJson(), enabledIds, timeoutMs],
      tmdbKey: tmdbKey,
      timeout: Duration(milliseconds: timeoutMs + 40000),
    );
    final streams = <StreamSource>[];
    final failures = <ScrapeFailure>[];
    final rawStreams = raw['streams'];
    if (rawStreams is List) {
      for (final entry in rawStreams) {
        if (entry is Map) {
          final mapped = StreamSource.tryFromEngineJson(Map<String, dynamic>.from(entry));
          if (mapped != null) streams.add(mapped);
        }
      }
    }
    final rawFailures = raw['failures'];
    if (rawFailures is List) {
      for (final entry in rawFailures) {
        if (entry is Map) {
          failures.add(ScrapeFailure(
            '${entry['source'] ?? 'Source'}',
            '${entry['message'] ?? 'failed'}',
          ));
        }
      }
    }
    return FilmScrapeResult(streams: streams, failures: failures);
  }

  static Future<List<StreamSource>> playtorrio({
    required String title,
    required bool isSeries,
    String? tmdbId,
    String? year,
    int? season,
    int? episode,
    String? tmdbKey,
  }) async {
    final raw = await EngineHost.instance.run<List<Object?>>(
      'playtorrio',
      [
        title,
        isSeries ? 'series' : 'movie',
        tmdbId == null || tmdbId.isEmpty ? null : tmdbId,
        int.tryParse(year ?? ''),
        season,
        episode,
      ],
      tmdbKey: tmdbKey,
      timeout: const Duration(seconds: 45),
    );
    final out = <StreamSource>[];
    for (final entry in raw) {
      if (entry is Map) {
        final mapped = Map<String, dynamic>.from(entry);
        mapped.putIfAbsent('sourceType', () => 'playtorrio');
        final stream = StreamSource.tryFromEngineJson(mapped);
        if (stream != null) out.add(stream);
      }
    }
    return out;
  }
}
