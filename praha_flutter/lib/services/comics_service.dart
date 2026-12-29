import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ComicsException implements Exception {
  final String message;
  const ComicsException(this.message);
  @override
  String toString() => message;
}

class ComickSeries {
  /// Composite id: `${sourceLabel}|${upstreamId|url}`.
  final String id;
  final String sourceLabel;
  final String title;
  /// Absolute series URL on the aggregator (used for chapter resolution).
  final String url;
  final String? cover;
  final num? latestChapter;
  const ComickSeries({
    required this.id,
    required this.sourceLabel,
    required this.title,
    required this.url,
    this.cover,
    this.latestChapter,
  });
}

class ComickChapter {
  /// Absolute chapter URL on the aggregator (used for page scraping).
  final String url;
  final String title;
  const ComickChapter({required this.url, required this.title});
}

/// Comick source (https://comick-source-api.notaspider.dev) — port of the
/// React app's `services/comickService.ts`. The API exposes search (NDJSON, one
/// JSON batch per upstream source) and chapter lists, but NOT page images;
/// chapter pages are scraped directly from the aggregator.
class ComicsService {
  ComicsService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const String apiOrigin = 'https://comick-source-api.notaspider.dev';
  static const String scraperUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
  static const String apiSearch = '$apiOrigin/api/search';
  static const String apiChapters = '$apiOrigin/api/chapters';

  final http.Client _http;

  /// Display names for the Comick source dropdown (id → label).
  static const List<({String id, String name})> sourceOptions = [
    (id: 'arven-comics', name: 'Arven Comics'),
    (id: 'asmodeus-scans', name: 'Asmodeus Scans'),
    (id: 'asurascan', name: 'AsuraScan'),
    (id: 'athrea-scans', name: 'Athrea Scans'),
    (id: 'demonicscans', name: 'DemonicScans'),
    (id: 'elf-toon', name: 'Elf Toon'),
    (id: 'eva-scans', name: 'Eva Scans'),
    (id: 'flamecomics', name: 'FlameComics'),
    (id: 'galaxy-degen-scans', name: 'Galaxy Degen Scans'),
    (id: 'hades-scans', name: 'Hades Scans'),
    (id: 'kappabeast', name: 'KappaBeast'),
    (id: 'kdt-scans', name: 'KDT Scans'),
    (id: 'kenscans', name: 'Kenscans'),
    (id: 'ks-group', name: 'KS Group'),
    (id: 'kuramanga', name: 'KuraManga'),
    (id: 'lagoonscans', name: 'LagoonScans'),
    (id: 'lhtranslation', name: 'LHTranslation'),
    (id: 'lua-comic', name: 'Lua Comic'),
    (id: 'madarascans', name: 'Madarascans'),
    (id: 'magus-manga', name: 'Magus Manga'),
    (id: 'mangago', name: 'Mangago'),
    (id: 'mangakatana', name: 'MangaKatana'),
    (id: 'mangaread', name: 'MangaRead'),
    (id: 'mangasushi', name: 'Mangasushi'),
    (id: 'mangataro', name: 'Mangataro'),
    (id: 'manhuaplus', name: 'Manhuaplus'),
    (id: 'mgeko', name: 'Mgeko'),
    (id: 'novelcool', name: 'NovelCool'),
    (id: 'project-suki', name: 'Project Suki'),
    (id: 'rd-scans', name: 'RD Scans'),
    (id: 'ritharscans', name: 'Ritharscans'),
    (id: 'rizz-fables', name: 'Rizz Fables'),
    (id: 'rokari-comics', name: 'Rokari Comics'),
    (id: 'scythe-scans', name: 'Scythe Scans'),
    (id: 'spider-scans', name: 'Spider Scans'),
    (id: 'stonescape', name: 'Stonescape'),
    (id: 'thunderscans', name: 'Thunderscans'),
    (id: 'topmanhua', name: 'TopManhua'),
    (id: 'utoon', name: 'UTOON'),
    (id: 'violetscans', name: 'Violetscans'),
    (id: 'vortex-scans', name: 'Vortex Scans'),
    (id: 'webtoon', name: 'WEBTOON'),
    (id: 'weebcentral', name: 'WeebCentral'),
    (id: 'writers\'-scans', name: "Writers' Scans"),
    (id: 'yaksha-comics', name: 'Yaksha Comics'),
    (id: 'yaksha-scans', name: 'Yaksha Scans'),
  ];

  static bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;
  }

  List<ComickSeries> _parseLines(String data, {String fallbackSource = 'Comick'}) {
    final series = <ComickSeries>[];
    for (final line in const LineSplitter().convert(data)) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('{')) continue;
      try {
        final batch = jsonDecode(trimmed);
        if (batch is! Map) continue;
        final sourceLabel = (batch['source'] ?? fallbackSource).toString();
        final results = batch['results'];
        if (results is! List) continue;
        for (final entry in results) {
          if (entry is! Map) continue;
          final url = (entry['url'] ?? '').toString();
          final title = (entry['title'] ?? '').toString().trim();
          if (!_isHttpUrl(url) || title.isEmpty) continue;
          final coverRaw = entry['coverImage'];
          final cover = coverRaw is String && _isHttpUrl(coverRaw) ? coverRaw : null;
          final latest = entry['latestChapter'];
          final latestNum = latest is num ? latest : num.tryParse('${latest ?? ''}');
          series.add(ComickSeries(
            id: '$sourceLabel|${entry['id'] ?? url}',
            sourceLabel: sourceLabel,
            title: title,
            url: url,
            cover: cover,
            latestChapter: latestNum == 0 ? null : latestNum,
          ));
        }
      } catch (_) {
        // Malformed batch line — skip it.
      }
    }
    return series;
  }

  Future<List<ComickSeries>> _searchSourceRaw(String query, String source) async {
    http.Response response;
    try {
      response = await _http
          .post(
            Uri.parse(apiSearch),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'query': query, 'source': source}),
          )
          .timeout(const Duration(seconds: 50));
    } catch (_) {
      return const [];
    }
    if (response.statusCode < 200 || response.statusCode >= 300) return const [];
    return _parseLines(utf8.decode(response.bodyBytes), fallbackSource: source);
  }

  /// Search Comick. [subSource] is a source id from [sourceOptions] or null
  /// for every source. [onBatch] receives each source's results as they arrive.
  Future<List<ComickSeries>> search(
    String query, {
    String? subSource,
    void Function(List<ComickSeries> batch)? onBatch,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final source = (subSource == null || subSource.isEmpty) ? 'all' : subSource;
    // The search endpoint validates source ids with SPACES ("vortex scans"),
    // unlike /api/sources which uses dashes ("vortex-scans").
    final searchSource = source == 'all' ? source : source.replaceAll('-', ' ');
    final batches = await _searchSourceRaw(trimmed, searchSource);
    final seen = <String>{};
    final fresh = <ComickSeries>[];
    for (final entry in batches) {
      final key = entry.title.toLowerCase();
      if (seen.add(key)) fresh.add(entry);
    }
    if (fresh.isNotEmpty) onBatch?.call(fresh);
    return fresh.take(40).toList();
  }

  /// Chapter list for a series page URL on its aggregator.
  Future<List<ComickChapter>> chapters(String seriesUrl) async {
    if (!_isHttpUrl(seriesUrl)) return const [];
    try {
      final response = await _http
          .post(
            Uri.parse(apiChapters),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'url': seriesUrl}),
          )
          .timeout(const Duration(seconds: 50));
      if (response.statusCode < 200 || response.statusCode >= 300) return const [];
      final parsed = jsonDecode(utf8.decode(response.bodyBytes));
      if (parsed is! Map) return const [];
      final rows = parsed['chapters'];
      if (rows is! List) return const [];
      final out = <ComickChapter>[];
      for (final chapter in rows) {
        if (chapter is! Map) continue;
        final url = (chapter['url'] ?? '').toString();
        if (!_isHttpUrl(url)) continue;
        final number = num.tryParse('${chapter['number'] ?? ''}');
        final titleRaw = (chapter['title'] ?? '').toString().trim();
        final title = titleRaw.isNotEmpty
            ? titleRaw
            : (number != null ? 'Chapter ${_trimNumber(number)}' : 'Chapter');
        out.add(ComickChapter(url: url, title: title));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static String _trimNumber(num value) {
    if (value == value.roundToDouble()) return value.round().toString();
    return value.toString();
  }

  /// Pulls page images out of an aggregator chapter page.
  Future<List<String>> chapterImages(String chapterUrl) async {
    if (!_isHttpUrl(chapterUrl)) return const [];
    http.Response response;
    try {
      response = await _http.get(
        Uri.parse(chapterUrl),
        headers: const {'User-Agent': scraperUa, 'Accept': 'text/html'},
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const ComicsException('The chapter source took too long to respond.');
    }
    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (RegExp(r'<title>[^<]*(?:just a moment|verify you are human)', caseSensitive: false).hasMatch(html)) {
      throw const ComicsException('This source requires verification before it will show the chapter.');
    }
    if (response.statusCode == 403 || response.statusCode == 401) {
      throw const ComicsException('This source declined access to the chapter.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const ComicsException('The chapter source is unavailable.');
    }
    return extractPageImages(html, chapterUrl);
  }

  void dispose() => _http.close();
}

const List<String> _imageSuffixes = ['.webp', '.jpg', '.jpeg', '.png'];

/// Pulls page images out of an aggregator chapter page. Covers and site chrome
/// live in different directories than the actual pages, so the largest group of
/// same-directory images wins.
List<String> extractPageImages(String html, String baseUrl) {
  final found = <String>[];
  void push(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    try {
      final resolved = Uri.parse(baseUrl).resolve(trimmed).toString();
      final lower = resolved.toLowerCase();
      if (!_imageSuffixes.any(lower.contains)) return;
      if (RegExp(r'\.(svg|ico)', caseSensitive: false).hasMatch(resolved)) return;
      if (RegExp(r'(logo|banner|icon|avatar|favicon|placeholder)', caseSensitive: false).hasMatch(resolved)) return;
      if (!found.contains(resolved)) found.add(resolved);
    } catch (_) {
      // Malformed URL fragment — skip.
    }
  }

  // Regex-free extraction: split tags and attribute values on plain strings.
  final tagParts = html.split('<img');
  for (var i = 1; i < tagParts.length; i += 1) {
    final tagBody = tagParts[i].split('>').first;
    for (final attr in const ['data-src', 'data-lazy-src', 'data-original', 'src', 'srcset']) {
      for (final quote in const ['"', "'"]) {
        final marker = '$attr=$quote';
        final start = tagBody.indexOf(marker);
        if (start == -1) continue;
        final valueStart = start + marker.length;
        final end = tagBody.indexOf(quote, valueStart);
        if (end == -1) continue;
        for (final piece in tagBody.substring(valueStart, end).split(',')) {
          push(piece.trim().split(' ').first);
        }
      }
    }
  }
  // Raw URLs embedded in scripts (Next.js hydration payloads etc.).
  for (final chunk in html.split('"')) {
    for (final piece in chunk.split(' ')) {
      final trimmed = piece.trim();
      if (trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('https://') || lower.startsWith('http://')) {
        push(trimmed);
      } else if (!lower.startsWith('/_next') &&
          lower.startsWith('/') &&
          _imageSuffixes.any(lower.contains)) {
        push(trimmed);
      }
    }
  }

  // Group by directory and keep the largest group (the actual page set).
  final groups = <String, List<String>>{};
  for (final url in found) {
    final dir = Uri.parse(url).resolve('.').toString();
    groups.putIfAbsent(dir, () => []).add(url);
  }
  var best = <String>[];
  for (final bucket in groups.values) {
    if (bucket.length > best.length) best = bucket;
  }
  return best.take(80).toList();
}
