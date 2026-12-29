import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/media_item.dart';

/// One upcoming release: an anime episode (SIMKL) or a film/series (TMDB).
class CalendarEntry {
  final String kind; // anime | movie | tv
  final String title;
  final String? posterUrl;
  final List<String> genres;
  final String? blurb;
  final DateTime date;
  final int? episode;
  final MediaItem? media;

  const CalendarEntry({
    required this.kind,
    required this.title,
    required this.date,
    this.posterUrl,
    this.genres = const [],
    this.blurb,
    this.episode,
    this.media,
  });
}

class CalendarDayGroup {
  final String label;
  final DateTime day;
  final List<CalendarEntry> entries;

  const CalendarDayGroup({required this.label, required this.day, required this.entries});
}

class CalendarException implements Exception {
  final String message;
  const CalendarException(this.message);

  @override
  String toString() => message;
}

const List<List<String>> calendarCountries = [
  ['US', 'United States'],
  ['IN', 'India'],
  ['GB', 'United Kingdom'],
  ['JP', 'Japan'],
  ['KR', 'South Korea'],
  ['FR', 'France'],
  ['DE', 'Germany'],
  ['ES', 'Spain'],
  ['IT', 'Italy'],
  ['BR', 'Brazil'],
  ['MX', 'Mexico'],
  ['CA', 'Canada'],
  ['AU', 'Australia'],
  ['AE', 'UAE'],
  ['SA', 'Saudi Arabia'],
  ['TR', 'Turkiye'],
  ['RU', 'Russia'],
  ['CN', 'China'],
  ['TW', 'Taiwan'],
  ['TH', 'Thailand'],
];

String calendarCountryName(String code) {
  for (final entry in calendarCountries) {
    if (entry[0] == code) return entry[1];
  }
  return code;
}

/// Release Calendar — a port of the React app's services/releaseCalendar.ts
/// (itself Hikari's): anime from SIMKL's public feed, films and series from
/// TMDB, grouped into day buckets with Today/Tomorrow labels.
class CalendarService {
  CalendarService({required this.tmdbApiKey, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const _simklLegacyUrl = 'https://data.simkl.in/calendar/anime.json';
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  final String tmdbApiKey;
  final http.Client _http;

  Future<String> _getText(String url, {Duration timeout = const Duration(seconds: 20)}) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url), headers: const {'accept': 'application/json'}).timeout(timeout);
    } on TimeoutException {
      throw const CalendarException('The calendar server took too long to answer.');
    } catch (_) {
      throw const CalendarException('Could not reach the calendar server.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CalendarException('The calendar server answered ${response.statusCode}.');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  static String _dayLabel(DateTime day, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(day.year, day.month, day.day);
    final date = '${_months[target.month - 1]} ${target.day.toString().padLeft(2, '0')}, ${target.year}';
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today, $date';
    if (diff == 1) return 'Tomorrow, $date';
    return '${_weekdays[target.weekday - 1]}, $date';
  }

  static List<CalendarDayGroup> groupByDay(List<CalendarEntry> entries, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final buckets = <DateTime, List<CalendarEntry>>{};
    for (final entry in entries) {
      final key = DateTime(entry.date.year, entry.date.month, entry.date.day);
      buckets.putIfAbsent(key, () => []).add(entry);
    }
    final days = buckets.keys.toList()..sort();
    return [
      for (final day in days)
        CalendarDayGroup(
          label: _dayLabel(day, reference),
          day: day,
          entries: buckets[day]!..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase())),
        ),
    ];
  }

  static DateTime? _parseDate(String value) {
    if (value.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(value.trim());
    if (parsed == null) return null;
    return parsed.toLocal();
  }

  /// SIMKL's legacy anime calendar (flat and nested entry shapes both occur).
  static List<CalendarEntry> parseSimklAnime(String raw) {
    dynamic root;
    try {
      root = jsonDecode(raw);
    } catch (_) {
      return const [];
    }
    List<dynamic> list = const [];
    if (root is List) {
      list = root;
    } else if (root is Map) {
      if (root['anime'] is List) {
        list = root['anime'] as List;
      } else if (root['items'] is List) {
        list = root['items'] as List;
      }
    }
    final out = <CalendarEntry>[];
    for (final rawEntry in list) {
      if (rawEntry is! Map) continue;
      final entry = Map<String, dynamic>.from(rawEntry);
      final media = entry['anime'] is Map ? Map<String, dynamic>.from(entry['anime'] as Map) : entry;
      final title = (media['title'] ?? media['name'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      String dateRaw = '';
      for (final key in ['airing_at', 'airingAt', 'date', 'release_date', 'releaseDate']) {
        final value = entry[key];
        if (value is String && value.trim().isNotEmpty) {
          dateRaw = value.trim();
          break;
        }
      }
      if (dateRaw.isEmpty && media['airing_at'] is String) dateRaw = (media['airing_at'] as String).trim();
      final airAt = _parseDate(dateRaw);
      if (airAt == null) continue;
      final posterRaw = (media['poster'] ?? entry['poster'] ?? '').toString().trim();
      final ids = entry['ids'] is Map ? entry['ids'] : (media['ids'] is Map ? media['ids'] : null);
      int? episode;
      final episodeObj = entry['episode'] is Map ? entry['episode'] : (media['episode'] is Map ? media['episode'] : null);
      if (episodeObj is Map && episodeObj['episode'] is num) episode = (episodeObj['episode'] as num).toInt();
      final tmdbRaw = ids is Map ? ids['tmdb'] : null;
      final tmdbId = (tmdbRaw is num || tmdbRaw is String) ? int.tryParse(tmdbRaw.toString()) : null;
      out.add(CalendarEntry(
        kind: 'anime',
        title: title,
        posterUrl: posterRaw.isEmpty ? null : 'https://simkl.in/posters/${posterRaw}_m.jpg',
        date: airAt,
        episode: episode,
        media: tmdbId == null
            ? null
            : MediaItem(id: tmdbId, type: MediaType.tv, title: title, overview: '', posterPath: null, streamTypeOverride: null),
      ));
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  Future<List<CalendarDayGroup>> animeCalendar({DateTime? now}) async {
    final body = await _getText(_simklLegacyUrl, timeout: const Duration(seconds: 30));
    return groupByDay(parseSimklAnime(body), now: now);
  }

  Future<Map<String, dynamic>?> _tmdb(String path, Map<String, String> params) async {
    if (tmdbApiKey.isEmpty) return null;
    final uri = Uri.parse('https://api.themoviedb.org/3$path').replace(queryParameters: {...params, 'api_key': tmdbApiKey});
    try {
      final response = await _http.get(uri, headers: const {'accept': 'application/json'}).timeout(const Duration(seconds: 16));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static String? _posterUrl(dynamic path) {
    if (path is String && path.isNotEmpty) return 'https://image.tmdb.org/t/p/w500$path';
    return null;
  }

  Future<List<CalendarDayGroup>> tmdbCalendar(String kind, String region, {DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final entries = <CalendarEntry>[];
    final seen = <int>{};
    if (kind == 'movie') {
      for (var page = 1; page <= 3; page++) {
        final data = await _tmdb('/movie/upcoming', {'region': region.toUpperCase(), 'page': '$page'});
        final results = data?['results'];
        if (results is! List || results.isEmpty) break;
        for (final raw in results) {
          if (raw is! Map) continue;
          final item = MediaItem.tryFromTmdb(Map<String, dynamic>.from(raw), typeHint: MediaType.movie);
          if (item == null || !seen.add(item.id)) continue;
          final date = _parseDate(item.releaseDate ?? '');
          if (date == null) continue;
          final floor = DateTime(reference.year, reference.month, reference.day).subtract(const Duration(days: 1));
          if (date.isBefore(floor)) continue;
          entries.add(CalendarEntry(
            kind: 'movie',
            title: item.title,
            posterUrl: _posterUrl(raw['poster_path']),
            blurb: item.overview.isEmpty ? null : item.overview,
            date: date,
            media: item,
          ));
        }
        final totalPages = data?['total_pages'];
        if (totalPages is num && page >= totalPages.toInt()) break;
      }
    } else {
      for (var page = 1; page <= 3; page++) {
        final data = await _tmdb('/tv/on_the_air', {'region': region.toUpperCase(), 'page': '$page'});
        final results = data?['results'];
        if (results is! List || results.isEmpty) break;
        for (final raw in results) {
          if (raw is! Map) continue;
          final item = MediaItem.tryFromTmdb(Map<String, dynamic>.from(raw), typeHint: MediaType.tv);
          if (item == null || !seen.add(item.id)) continue;
          entries.add(CalendarEntry(
            kind: 'tv',
            title: item.title,
            posterUrl: _posterUrl(raw['poster_path']),
            blurb: item.overview.isEmpty ? null : item.overview,
            date: DateTime(reference.year, reference.month, reference.day),
            media: item,
          ));
        }
        final totalPages = data?['total_pages'];
        if (totalPages is num && page >= totalPages.toInt()) break;
      }
    }
    return groupByDay(entries, now: reference);
  }

  void dispose() => _http.close();
}
