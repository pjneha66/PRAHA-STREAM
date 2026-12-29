import 'dart:convert';

import 'package:http/http.dart' as http;

/// One community-verified intro segment.
class IntroSegment {
  final double start;
  final double end;
  final String label;

  const IntroSegment({required this.start, required this.end, this.label = 'Skip Intro'});
}

/// Port of services/introService.ts: IntroDB episode intro timestamps.
class IntroService {
  IntroService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, List<IntroSegment>> _cache = {};

  Future<List<IntroSegment>> fetchSegments({String? imdbId, int? season, int? episode}) async {
    if (imdbId == null || !imdbId.startsWith('tt') || season == null || episode == null) return const [];
    final key = '$imdbId:$season:$episode';
    final cached = _cache[key];
    if (cached != null) return cached;
    try {
      final uri = Uri.parse('https://api.introdb.app/intro').replace(queryParameters: {
        'imdb_id': imdbId,
        'season': '$season',
        'episode': '$episode',
      });
      final response = await _http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _cache[key] = const [];
        return const [];
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map) {
        final start = data['start_sec'] is num
            ? (data['start_sec'] as num).toDouble()
            : data['start_ms'] is num
                ? (data['start_ms'] as num).toDouble() / 1000
                : null;
        final end = data['end_sec'] is num
            ? (data['end_sec'] as num).toDouble()
            : data['end_ms'] is num
                ? (data['end_ms'] as num).toDouble() / 1000
                : null;
        if (start != null && end != null && end > start + 5) {
          final segments = [IntroSegment(start: start, end: end)];
          _cache[key] = segments;
          return segments;
        }
      }
    } catch (_) {
      // Non-fatal: simply hide Skip Intro when unavailable.
    }
    _cache[key] = const [];
    return const [];
  }

  void dispose() => _http.close();
}
