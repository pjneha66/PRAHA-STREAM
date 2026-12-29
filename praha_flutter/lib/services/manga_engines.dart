import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;

import '../data/manga_sites.dart';

class MangaSiteException implements Exception {
  final String message;
  const MangaSiteException(this.message);
  @override
  String toString() => message;
}

class SiteMangaCard {
  /// Stable within the site: its absolute series URL.
  final String id;
  final String url;
  final String title;
  final String? cover;
  final String? author;
  const SiteMangaCard({required this.id, required this.url, required this.title, this.cover, this.author});
}

class SiteChapterLink {
  final String url;
  final String title;
  final double? number;
  const SiteChapterLink({required this.url, required this.title, this.number});
}

/// A chapter's pages, plus any headers its image host needs (MANGA Plus signs
/// its picture URLs for a token the answer sets).
class SitePagesResult {
  final List<String> urls;
  final Map<String, String> headers;
  const SitePagesResult(this.urls, {this.headers = const {}});
}

const Map<String, String> _ua = {
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0 Mobile Safari/537.36',
};

String _clean(String? value) => (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

String _absolute(String? href, String base) {
  if (href == null || href.trim().isEmpty) return '';
  try {
    final resolved = Uri.parse(base).resolve(href.trim());
    if (resolved.scheme != 'http' && resolved.scheme != 'https') return '';
    return resolved.toString();
  } catch (_) {
    return '';
  }
}

/// "Chapter 12.5", "Ch. 4", "Vol.2 Ch.7" → 12.5, 4, 7.
double? chapterNumberOf([String? a, String? b, String? c, String? d]) {
  final primary = RegExp(r'(?:chapter|chap|ch\.?|episode|ep\.?|#)\s*(\d+(?:\.\d+)?)', caseSensitive: false);
  final any = RegExp(r'(\d+(?:\.\d+)?)');
  for (final candidate in [a, b, c, d]) {
    if (candidate == null || candidate.isEmpty) continue;
    final match = primary.firstMatch(candidate) ?? any.firstMatch(candidate);
    if (match != null) {
      final value = double.tryParse(match.group(1)!);
      if (value != null) return value;
    }
  }
  return null;
}

dom.Document _parseHtml(String html) => html_parser.parse(html);

String? _attr(dom.Element el, String name) => el.attributes[name];

String? _imageOf(dom.Element card, String base) {
  final img = card.querySelector('img');
  if (img == null) return null;
  final src = _attr(img, 'data-src') ?? _attr(img, 'data-lazy-src') ?? _attr(img, 'src') ?? '';
  final full = _absolute(src, base);
  return full.isEmpty || full.startsWith('data:') ? null : full;
}

dom.Element? _closest(dom.Element el, Set<String> tags) {
  dom.Element? current = el;
  while (current != null) {
    if (tags.contains(current.localName)) return current;
    final parent = current.parent;
    current = parent is dom.Element ? parent : null;
  }
  return null;
}

/// The Dean Edwards packer, decoded (port of the React app's `jsPacker.ts`).
final RegExp _packed =
    RegExp(r"\}\('((?:\\'|[^'])*)',\s*(\d+),\s*(\d+),\s*'((?:\\'|[^'])*)'\.split\('\|'\)");

String _wordKey(int index, int radix) {
  final digit = index % radix;
  final rest = index < radix ? '' : _wordKey(index ~/ radix, radix);
  return rest + (digit > 35 ? String.fromCharCode(digit + 29) : digit.toRadixString(36));
}

String? unpackJs(String body) {
  final match = _packed.firstMatch(body);
  if (match == null) return null;
  final payload = match.group(1)!;
  final radix = int.tryParse(match.group(2)!) ?? 0;
  var count = int.tryParse(match.group(3)!) ?? 0;
  final words = match.group(4)!.split('|');
  if (radix < 2) return null;
  final dictionary = <String, String>{};
  while (count > 0) {
    count -= 1;
    final key = _wordKey(count, radix);
    dictionary[key] = count < words.length && words[count].isNotEmpty ? words[count] : key;
  }
  return payload.replaceAll("\\'", "'").replaceAllMapped(RegExp(r'\b\w+\b'), (m) => dictionary[m[0]!] ?? m[0]!);
}

Uint8List base64UrlBytes(String value) {
  final padded = value.padRight(((value.length + 3) ~/ 4) * 4, '=');
  return Uint8List.fromList(base64Url.decode(padded.replaceAll('-', '+').replaceAll('_', '/')));
}

List<String>? sealedParts(String value) {
  final parts = value.split(':');
  if (parts.length != 6 || parts[0] != 'enc' || parts[1] != 'v1') return null;
  return parts;
}

String openSealedList(Uint8List key, List<String> parts) {
  final iv = base64UrlBytes(parts[3]);
  final tag = base64UrlBytes(parts[4]);
  final data = base64UrlBytes(parts[5]);
  final sealed = Uint8List(data.length + tag.length)..setAll(0, data)..setAll(data.length, tag);
  final cipher = pc.GCMBlockCipher(pc.AESEngine())
    ..init(false, pc.AEADParameters(pc.KeyParameter(key), 128, iv, Uint8List(0)));
  final clear = cipher.process(sealed);
  return utf8.decode(clear);
}

List<String> mangaHubPageUrls(String payload) {
  Object? parsed;
  try {
    parsed = jsonDecode(payload);
  } catch (_) {
    return const [];
  }
  if (parsed is! Map) return const [];
  final prefix = (parsed['p'] ?? '').toString().replaceFirst(RegExp(r'^/'), '');
  final list = parsed['i'];
  if (list is! List) return const [];
  return [
    for (final entry in list)
      if (entry.toString().isNotEmpty) 'https://imgx.mghcdn.com/$prefix${entry.toString()}',
  ];
}

String? mangaHubAccess(String? cookies) {
  final match = RegExp(r'mhub_access=([^;,\s]+)').firstMatch(cookies ?? '');
  return match?.group(1);
}

String? mangaHubDataSourceKey(String js, String base) {
  final String host;
  try {
    host = Uri.parse(base).host;
  } catch (_) {
    return null;
  }
  final bare = host.replaceFirst(RegExp(r'^www\.'), '');
  final escaped = bare.replaceAllMapped(RegExp(r'[.*+?^${}()|[\]\\]'), (m) => '\\${m[0]}');
  final match = RegExp('domain:"$escaped",[^}]*dataSourceKey:"([a-z0-9]+)"').firstMatch(js);
  return match?.group(1);
}

// ── The engine dispatch ─────────────────────────────────────────────────────

/// Port of the React app's `services/mangaEngines.ts`: every parser family
/// VyseTV's roster names, against the live sites.
class MangaEngines {
  MangaEngines({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const Set<String> families = {
    'Madara', 'Themesia', 'OneSeries', 'BloggerSite', 'GigaViewer', 'FoOlSlide', 'Guya',
    'MangaPark', 'MangaBats', 'MangaKatana', 'MangaTown', 'FlameComics', 'FoxHere', 'MangaHubSite',
    'MangaPlus',
  };

  static bool hasEngine(String engine) => families.contains(engine);

  final Map<String, ({String access, String code})> _hubReady = {};
  final Map<String, Uint8List> _hubKeys = {};

  void clearCache() {
    _hubReady.clear();
    _hubKeys.clear();
    _titlesCache = null;
  }

  void dispose() => _http.close();

  Future<http.Response> _fetch(
    MangaSite site,
    String url, {
    Map<String, String>? headers,
    String method = 'GET',
    String? body,
    int timeoutSeconds = 18,
  }) async {
    final request = http.Request(method, Uri.parse(url));
    request.headers.addAll({..._ua, ...?headers});
    if (body != null) request.body = body;
    try {
      final streamed = await _http.send(request).timeout(Duration(seconds: timeoutSeconds));
      return await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw MangaSiteException('${site.name} took too long to answer.');
    } catch (_) {
      throw MangaSiteException('Could not reach ${site.name}. Check your connection.');
    }
  }

  Future<String> _text(MangaSite site, String url, {Map<String, String>? headers}) async {
    final response = await _fetch(site, url, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MangaSiteException('${site.name} answered ${response.statusCode}.');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<String> _textPost(String url, Map<String, String> body, {Map<String, String>? headers}) async {
    final request = http.Request('POST', Uri.parse(url));
    request.headers.addAll({..._ua, 'Content-Type': 'application/x-www-form-urlencoded', ...?headers});
    request.body = body.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');
    try {
      final streamed = await _http.send(request).timeout(const Duration(seconds: 15));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MangaSiteException('HTTP ${response.statusCode}');
      }
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } catch (e) {
      if (e is MangaSiteException) rethrow;
      throw const MangaSiteException('The site did not answer.');
    }
  }

  Future<dynamic> _json(MangaSite site, String url) async {
    try {
      final body = await _text(site, url);
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  Future<dom.Document> _page(MangaSite site, String url, {Map<String, String>? headers}) async {
    return _parseHtml(await _text(site, url, headers: headers));
  }

  // ── Dispatch ──────────────────────────────────────────────────────────────

  Future<List<SiteMangaCard>> searchSite(MangaSite site, String query, {int page = 1}) async {
    switch (site.engine) {
      case 'Madara': return _madaraSearch(site, query, page);
      case 'Themesia': return _themesiaSearch(site, query, page);
      case 'OneSeries':
        if (page > 1) return const [];
        final card = await _oneSeriesCard(site);
        return card != null && card.title.toLowerCase().contains(query.toLowerCase()) ? [card] : const [];
      case 'BloggerSite': return _bloggerSearch(site, query, page);
      case 'GigaViewer': return _gigaViewerSearch(site, query, page);
      case 'FoOlSlide': return _foOlSlideSearch(site, query, page);
      case 'Guya':
        if (page > 1) return const [];
        return (await _guyaAll(site)).where((c) => c.title.toLowerCase().contains(query.toLowerCase())).toList();
      case 'MangaPark': return _mangaParkSearch(site, query, page);
      case 'MangaBats': return _mangaBatsSearch(site, query, page);
      case 'MangaKatana': return _mangaKatanaSearch(site, query, page);
      case 'MangaTown': return _mangaTownSearch(site, query, page);
      case 'FlameComics':
        if (page > 1) return const [];
        return (await _flameAll(site)).where((c) => c.title.toLowerCase().contains(query.toLowerCase())).toList();
      case 'FoxHere': return _foxSearch(site, query, page);
      case 'MangaHubSite': return _mangaHubSearch(site, query, page);
      case 'MangaPlus':
        if (page > 1) return const [];
        return _mangaPlusCards(site, 'All', query);
      default: return const [];
    }
  }

  Future<List<SiteMangaCard>> listSite(MangaSite site, String list, {int page = 1}) async {
    switch (site.engine) {
      case 'Madara': return _madaraList(site, list, page);
      case 'Themesia': return _themesiaList(site, list, page);
      case 'OneSeries':
        if (page > 1) return const [];
        final card = await _oneSeriesCard(site);
        return card == null ? const [] : [card];
      case 'BloggerSite': return _bloggerSearch(site, '', page);
      case 'GigaViewer':
        if (page > 1) return const [];
        return _gigaViewerCards(site);
      case 'FoOlSlide': return _foOlSlideList(site, list, page);
      case 'Guya':
        if (page > 1) return const [];
        return _guyaAll(site);
      case 'MangaPark': return _mangaParkList(site, list, page);
      case 'MangaBats': return _mangaBatsList(site, list, page);
      case 'MangaKatana': return _mangaKatanaList(site, list, page);
      case 'MangaTown': return _mangaTownList(site, list, page);
      case 'FlameComics': return _flameList(site, list, page);
      case 'FoxHere': return _foxList(site, list, page);
      case 'MangaHubSite': return _mangaHubList(site, list, page);
      case 'MangaPlus':
        if (page > 1) return const [];
        return _mangaPlusCards(site, list, '');
      default: return const [];
    }
  }

  Future<List<SiteChapterLink>> chaptersOf(MangaSite site, String url) async {
    switch (site.engine) {
      case 'Madara': return _madaraChapters(site, url);
      case 'Themesia': return _themesiaChapters(site, url);
      case 'OneSeries': return _oneSeriesChapters(site, url);
      case 'BloggerSite': return _bloggerChapters(site, url);
      case 'GigaViewer': return _gigaViewerChapters(site, url);
      case 'FoOlSlide': return _foOlSlideChapters(site, url);
      case 'Guya': return _guyaChapters(site, url);
      case 'MangaPark': return _mangaParkChapters(site, url);
      case 'MangaBats': return _mangaBatsChapters(site, url);
      case 'MangaKatana': return _mangaKatanaChapters(site, url);
      case 'MangaTown': return _mangaTownChapters(site, url);
      case 'FlameComics': return _flameChapters(site, url);
      case 'FoxHere': return _foxChapters(site, url);
      case 'MangaHubSite': return _mangaHubChapters(site, url);
      case 'MangaPlus': return _mangaPlusChaptersOf(site, url);
      default: return const [];
    }
  }

  Future<SitePagesResult> pagesOf(MangaSite site, String url) async {
    switch (site.engine) {
      case 'Madara': return SitePagesResult(await _madaraPages(site, url));
      case 'Themesia': return SitePagesResult(await _themesiaPages(site, url));
      case 'OneSeries': return const SitePagesResult([]);
      case 'BloggerSite': return SitePagesResult(await _bloggerPages(site, url));
      case 'GigaViewer': return SitePagesResult(await _gigaViewerPages(site, url));
      case 'FoOlSlide': return SitePagesResult(await _foOlSlidePages(site, url));
      case 'Guya': return SitePagesResult(await _guyaPages(site, url));
      case 'MangaPark': return SitePagesResult(await _mangaParkPages(site, url));
      case 'MangaBats': return SitePagesResult(await _mangaBatsPages(site, url));
      case 'MangaKatana': return SitePagesResult(await _mangaKatanaPages(site, url));
      case 'MangaTown': return SitePagesResult(await _mangaTownPages(site, url));
      case 'FlameComics': return SitePagesResult(await _flamePages(site, url));
      case 'FoxHere': return SitePagesResult(await _foxPages(site, url));
      case 'MangaHubSite': return SitePagesResult(await _mangaHubPages(site, url));
      case 'MangaPlus': return _mangaPlusPagesOf(url);
      default: return const SitePagesResult([]);
    }
  }

  // ── Madara ────────────────────────────────────────────────────────────────

  static const _madaraCardsSel =
      '.c-tabs-item__content, .page-item-detail, .manga-item, .page-listing-item .col-6, .row.c-tabs-item';

  String _madaraPage(int page) => page > 1 ? 'page/$page/' : '';

  List<SiteMangaCard> _madaraCards(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final card in doc.querySelectorAll(_madaraCardsSel)) {
      final anchor = card.querySelector(
              '.post-title a, h3 a, h4 a, h5 a, .manga-title a, .item-summary a') ??
          card.querySelector('a[href]');
      if (anchor == null) continue;
      final url = _absolute(_attr(anchor, 'href'), base);
      final title = _clean(anchor.text).isNotEmpty ? _clean(anchor.text) : _clean(_attr(anchor, 'title'));
      if (url.isEmpty || title.isEmpty || !seen.add(url)) continue;
      out.add(SiteMangaCard(id: url, url: url, title: title, cover: _imageOf(card, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _madaraSearch(MangaSite site, String query, int page) async {
    final url = '${site.base}/${_madaraPage(page)}?s=${Uri.encodeQueryComponent(query)}&post_type=wp-manga';
    return _madaraCards(await _page(site, url), site.base);
  }

  Future<List<SiteMangaCard>> _madaraList(MangaSite site, String list, int page) async {
    final order = list == 'Popular' ? 'views' : 'latest';
    final url = '${site.base}/${_madaraPage(page)}?s=&post_type=wp-manga&m_orderby=$order';
    return _madaraCards(await _page(site, url), site.base);
  }

  Future<List<SiteChapterLink>> _madaraChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    List<SiteChapterLink> collect(dom.Document root) {
      final chapters = <SiteChapterLink>[];
      for (final row in root.querySelectorAll('li.wp-manga-chapter')) {
        final anchor = row.querySelector('a');
        if (anchor == null) continue;
        final link = _absolute(_attr(anchor, 'href'), site.base);
        if (link.isEmpty) continue;
        final locked = row.classes.contains('premium-block') ||
            (row.querySelector('.premium, .coin, i.fa-lock') != null && !link.contains('/chapter'));
        if (locked) continue;
        final labelEl = row.querySelector('.chapter-release-date, .chapter-title, a');
        final label = _clean(labelEl?.text);
        final title = label.isNotEmpty ? label : _clean(anchor.text);
        chapters.add(SiteChapterLink(url: link, title: title, number: chapterNumberOf(title, link)));
      }
      return chapters;
    }

    final direct = collect(doc);
    if (direct.isNotEmpty) return direct;
    try {
      final ajax = _parseHtml(await _text(site, '${url}ajax/chapters/', headers: {
        'Referer': url,
        'X-Requested-With': 'XMLHttpRequest',
      }));
      final fetched = collect(ajax);
      if (fetched.isNotEmpty) return fetched;
    } catch (_) {
      // The series page itself is all this site offers.
    }
    return const [];
  }

  Future<List<String>> _madaraPages(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final pages = <String>[];
    for (final img in doc.querySelectorAll(
        '.reading-content img, .page-break img, img.wp-manga-chapter-img, .read-container img')) {
      final src = _attr(img, 'data-src') ?? _attr(img, 'src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  // ── MangaThemesia ─────────────────────────────────────────────────────────

  static const _themesiaCardsSel = '.bsx, .bs .bsx, .listupd .bs, .listupd .utao .uta, .film-list .flw-item';

  Future<String> _themesiaDir(MangaSite site) async {
    try {
      final doc = await _page(site, '${site.base}/');
      final counts = <String, int>{};
      for (final el in doc.querySelectorAll('.bsx a[href], .bs a[href], .listupd a[href]')) {
        final href = _absolute(_attr(el, 'href'), site.base);
        if (href.isEmpty) continue;
        final segments = Uri.parse(href).pathSegments.where((s) => s.isNotEmpty).toList();
        if (segments.isNotEmpty) counts[segments.first] = (counts[segments.first] ?? 0) + 1;
      }
      if (counts.isEmpty) return 'manga';
      final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
      return top.key;
    } catch (_) {
      return 'manga';
    }
  }

  List<SiteMangaCard> _themesiaCards(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final card in doc.querySelectorAll(_themesiaCardsSel)) {
      final anchor = card.querySelector('a[href]');
      if (anchor == null) continue;
      final url = _absolute(_attr(anchor, 'href'), base);
      var title = _clean(card.querySelector('.tt, .ntitle, h3, h4, .title')?.text);
      if (title.isEmpty) title = _clean(_attr(anchor, 'title'));
      if (url.isEmpty || title.isEmpty || !seen.add(url)) continue;
      out.add(SiteMangaCard(id: url, url: url, title: title, cover: _imageOf(card, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _themesiaSearch(MangaSite site, String query, int page) async {
    final q = Uri.encodeQueryComponent(query);
    final first = _themesiaCards(
        await _page(site, page > 1 ? '${site.base}/page/$page/?s=$q' : '${site.base}/?s=$q'), site.base);
    if (first.isNotEmpty || page > 1) return first;
    try {
      final dir = await _themesiaDir(site);
      return _themesiaCards(await _page(site, '${site.base}/$dir/?title=$q&page=$page'), site.base);
    } catch (_) {
      return first;
    }
  }

  Future<List<SiteMangaCard>> _themesiaList(MangaSite site, String list, int page) async {
    final dir = await _themesiaDir(site);
    final order = list == 'Popular' ? 'popular' : 'update';
    return _themesiaCards(await _page(site, '${site.base}/$dir/?page=$page&order=$order'), site.base);
  }

  Future<List<SiteChapterLink>> _themesiaChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final chapters = <SiteChapterLink>[];
    final seen = <String>{};
    for (final row in doc.querySelectorAll('#chapterlist li, .eplister li, .cl li')) {
      final anchor = row.querySelector('a[href]');
      if (anchor == null) continue;
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      final label = _clean(row.querySelector('.chapternum, .epl-num, .lchx')?.text);
      final title = label.isNotEmpty ? label : _clean(anchor.text);
      final declared = double.tryParse(_attr(row, 'data-num') ?? '');
      chapters.add(SiteChapterLink(
        url: link,
        title: title,
        number: declared ?? chapterNumberOf(title, link),
      ));
    }
    return chapters;
  }

  static List<String> themesiaPagesFromHtml(String html, String base) {
    final blob = RegExp(r'ts_reader\.run\((\{[\s\S]*?\})\);').firstMatch(html)?.group(1);
    if (blob != null) {
      try {
        final parsed = jsonDecode(blob);
        if (parsed is Map && parsed['sources'] is List) {
          for (final source in parsed['sources'] as List) {
            if (source is! Map || source['images'] is! List) continue;
            final images = [
              for (final image in source['images'] as List)
                if (_absolute('$image', base).isNotEmpty) _absolute('$image', base),
            ];
            if (images.isNotEmpty) return images;
          }
        }
      } catch (_) {
        final list = RegExp(r'"images"\s*:\s*\[([\s\S]*?)\]').firstMatch(blob)?.group(1);
        if (list != null) {
          final images = [
            for (final match in RegExp(r'"([^"]+)"').allMatches(list))
              if (_absolute(match.group(1)!.replaceAll(r'\/', '/'), base).isNotEmpty)
                _absolute(match.group(1)!.replaceAll(r'\/', '/'), base),
          ];
          if (images.isNotEmpty) return images;
        }
      }
    }
    final doc = _parseHtml(html);
    final pages = <String>[];
    for (final img in doc.querySelectorAll('#readerarea img, .reader-area img, .rdminimal img')) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, base);
      if (full.isNotEmpty && !RegExp(r'\.(svg|gif)$', caseSensitive: false).hasMatch(full) && !pages.contains(full)) {
        pages.add(full);
      }
    }
    return pages;
  }

  Future<List<String>> _themesiaPages(MangaSite site, String url) async {
    return themesiaPagesFromHtml(await _text(site, url), site.base);
  }

  // ── OneSeries ─────────────────────────────────────────────────────────────

  static final _oneSeriesLink = RegExp(r'(chapter|/ch|episode)[-_/]?\d', caseSensitive: false);
  static final _oneSeriesNoise = RegExp(
    r'^\s*(read|online)\s+|\s*[-–—|:]\s*(read|latest|all|full|new|\[).*$|\s+(manga|manhwa|manhua)\s+(online|series).*$|\s+online\b.*$|\s*\[.*?\]\s*',
    caseSensitive: false,
  );
  static final _oneSeriesStatus = RegExp(r'^\s*[1-5]\d\d\b');

  Future<SiteMangaCard?> _oneSeriesCard(MangaSite site) async {
    final doc = await _page(site, site.base);
    String meta(String property) {
      final el = doc.querySelector('meta[property="$property"]');
      return el == null ? '' : (_attr(el, 'content') ?? '');
    }
    var title = _clean(doc.querySelector('h1')?.text);
    if (title.isEmpty || title.length > 80) title = _clean(meta('og:title'));
    if (title.isEmpty) title = _clean(doc.querySelector('title')?.text);
    title = title.replaceAll(_oneSeriesNoise, '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_oneSeriesStatus.hasMatch(title)) return null;
    final coverSrc = meta('og:image').isNotEmpty
        ? meta('og:image')
        : (_attr(doc.querySelector('.entry-content img, article img, main img, .summary_image img') ?? dom.Element.tag('img'), 'src') ?? '');
    final cover = _absolute(coverSrc, site.base);
    final host = Uri.tryParse(site.base)?.host ?? site.base;
    return SiteMangaCard(
      id: site.base,
      url: site.base,
      title: title.isEmpty ? host : title,
      cover: cover.isEmpty ? null : cover,
    );
  }

  Future<List<SiteChapterLink>> _oneSeriesChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final chapters = <SiteChapterLink>[];
    final seen = <String>{};
    final origin = Uri.tryParse(site.base)?.origin ?? site.base;
    for (final anchor in doc.querySelectorAll('a[href]')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      if (!link.startsWith(origin)) continue;
      final path = Uri.parse(link).path;
      if (!_oneSeriesLink.hasMatch(path)) continue;
      final copy = anchor.clone(true);
      for (final skip in copy.querySelectorAll('img, svg, .date, time')) {
        skip.remove();
      }
      var title = _clean(copy.text);
      final number = chapterNumberOf(title, link, path.replaceAll('-', ' '));
      if (title.isEmpty) {
        title = number != null
            ? 'Chapter ${_trimNum(number)}'
            : (path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? 'Chapter');
      }
      if (title.length > 80) title = 'Chapter ${number == null ? '' : _trimNum(number)}'.trim();
      chapters.add(SiteChapterLink(url: link, title: title, number: number));
    }
    return chapters;
  }

  // ── BloggerSite ───────────────────────────────────────────────────────────

  SiteMangaCard _bloggerPost(dynamic entry, String base) {
    final map = entry is Map ? entry : const {};
    final title = _clean(map['title'] is Map ? '${(map['title'] as Map)['\$t'] ?? ''}' : '');
    var url = '';
    if (map['link'] is List) {
      for (final link in map['link'] as List) {
        if (link is Map && link['rel'] == 'alternate') {
          url = _clean('${link['href'] ?? ''}');
          break;
        }
      }
    }
    final content = '${(map['content'] is Map ? (map['content'] as Map)['\$t'] : null) ?? (map['summary'] is Map ? (map['summary'] as Map)['\$t'] : null) ?? ''}';
    final src = RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(content)?.group(1) ?? '';
    final cover = _absolute(
      src.replaceAllMapped(RegExp(r'/s\d+(-c)?/'), (m) => '/s400/').replaceAllMapped(RegExp(r'=s\d+(-c)?$'), (m) => '=s400'),
      base,
    );
    final absoluteUrl = _absolute(url, base);
    return SiteMangaCard(id: absoluteUrl, url: absoluteUrl, title: title, cover: cover.isEmpty ? null : cover);
  }

  Future<String> _bloggerSeriesLabel(MangaSite site) async {
    final feed = await _json(site, '${site.base}/feeds/posts/summary?alt=json&max-results=0');
    if (feed is! Map) return '';
    final category = (feed['feed'] is Map) ? (feed['feed'] as Map)['category'] : null;
    final terms = category is List
        ? [for (final entry in category) if (entry is Map) '${entry['term'] ?? ''}']
        : <String>[];
    for (final term in terms) {
      if (RegExp('chapter', caseSensitive: false).hasMatch(term)) return term;
    }
    return terms.isEmpty ? '' : terms.first;
  }

  Future<List<SiteMangaCard>> _bloggerSearch(MangaSite site, String query, int page) async {
    final label = await _bloggerSeriesLabel(site);
    final start = (page - 1) * 30 + 1;
    final path = label.isNotEmpty
        ? 'feeds/posts/default/-/${Uri.encodeComponent(label)}?alt=json&max-results=30&start-index=$start&q=${Uri.encodeQueryComponent(query)}'
        : 'feeds/posts/default?alt=json&max-results=30&start-index=$start&q=${Uri.encodeQueryComponent(query)}';
    final feed = await _json(site, '${site.base}/$path');
    final entries = (feed is Map && feed['feed'] is Map && (feed['feed'] as Map)['entry'] is List)
        ? (feed['feed'] as Map)['entry'] as List
        : const [];
    return entries.map((e) => _bloggerPost(e, site.base)).where((c) => c.url.isNotEmpty && c.title.isNotEmpty).toList();
  }

  Future<List<SiteChapterLink>> _bloggerChapters(MangaSite site, String url) async {
    final label = await _bloggerSeriesLabel(site);
    final feed = label.isNotEmpty
        ? await _json(site, '${site.base}/feeds/posts/default/-/${Uri.encodeComponent(label)}?alt=json&max-results=150')
        : await _json(site, '${site.base}/feeds/posts/default?alt=json&max-results=150&q=${Uri.encodeQueryComponent('"$url"')}');
    final entries = (feed is Map && feed['feed'] is Map && (feed['feed'] as Map)['entry'] is List)
        ? (feed['feed'] as Map)['entry'] as List
        : const [];
    final cards = entries
        .map((e) => _bloggerPost(e, site.base))
        .where((c) => c.url.isNotEmpty && c.title.isNotEmpty)
        .toList()
      ..sort((a, b) => (chapterNumberOf(b.title) ?? 0).compareTo(chapterNumberOf(a.title) ?? 0));
    return cards
        .map((c) => SiteChapterLink(url: c.url, title: c.title, number: chapterNumberOf(c.title, c.url)))
        .toList();
  }

  Future<List<String>> _bloggerPages(MangaSite site, String url) async {
    final post = RegExp(r'#post=(\d+)').firstMatch(url)?.group(1);
    if (post != null) {
      final feed = await _json(site, '${site.base}/feeds/posts/default/$post?alt=json');
      final entries = (feed is Map && feed['feed'] is Map && (feed['feed'] as Map)['entry'] is List)
          ? (feed['feed'] as Map)['entry'] as List
          : const [];
      if (entries.isNotEmpty) {
        final entry = entries.first;
        final html = '${entry is Map && entry['content'] is Map ? (entry['content'] as Map)['\$t'] ?? '' : ''}';
        final images = [
          for (final match in RegExp(r'''<img[^>]+?src=["']([^"']+)["']''').allMatches(html))
            if (_absolute(
                  match.group(1)!.replaceAll('&amp;', '&').replaceAllMapped(RegExp(r'/s\d+(-c)?/'), (m) => '/s0/'),
                  site.base,
                ).isNotEmpty)
              _absolute(
                match.group(1)!.replaceAll('&amp;', '&').replaceAllMapped(RegExp(r'/s\d+(-c)?/'), (m) => '/s0/'),
                site.base,
              ),
        ].where((image) => !RegExp(r'\.(gif|svg)$', caseSensitive: false).hasMatch(image) && !RegExp('logo|icon|avatar|banner', caseSensitive: false).hasMatch(image)).toList();
        if (images.isNotEmpty) return images;
      }
    }
    final doc = await _page(site, url);
    final scoped = doc.querySelector('.post-body, .entry-content, #reader, article');
    final pages = <String>[];
    final imgs = scoped != null ? scoped.querySelectorAll('img') : doc.querySelectorAll('img');
    for (final img in imgs) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !RegExp(r'\.(svg|gif)$', caseSensitive: false).hasMatch(full) && !pages.contains(full)) {
        pages.add(full);
      }
    }
    return pages;
  }

  // ── GigaViewer ────────────────────────────────────────────────────────────

  Future<List<SiteMangaCard>> _gigaViewerCards(MangaSite site) async {
    final doc = await _page(site, site.base);
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final card in doc.querySelectorAll(
        '.series-list-item, .search-result-item, li[class*="series"], .test-readable-product-item')) {
      final anchor = card.querySelector('a[href*="/episode/"]');
      if (anchor == null) continue;
      final url = _absolute(_attr(anchor, 'href'), site.base);
      if (url.isEmpty || !seen.add(url)) continue;
      var title = _clean(card.querySelector('h2, h3, .series-list-title, p')?.text);
      if (title.isEmpty) title = _clean(_attr(card.querySelector('img') ?? dom.Element.tag('img'), 'alt'));
      if (title.isEmpty) continue;
      final cover = _imageOf(card, site.base);
      out.add(SiteMangaCard(
        id: url,
        url: url,
        title: title,
        cover: cover != null && !cover.contains('spacer') ? cover : null,
      ));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _gigaViewerSearch(MangaSite site, String query, int page) async {
    final cards = await _gigaViewerCards(site);
    final needle = query.toLowerCase();
    return page > 1 ? const [] : cards.where((card) => card.title.toLowerCase().contains(needle)).toList();
  }

  Future<List<SiteChapterLink>> _gigaViewerChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final chapters = <SiteChapterLink>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('a[href*="/episode/"]')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      var title = _clean(anchor.querySelector('h2, h3, h4, p')?.text);
      if (title.isEmpty) title = _clean(anchor.text);
      chapters.add(SiteChapterLink(url: link, title: title.isEmpty ? 'Episode' : title, number: chapterNumberOf(title, link)));
    }
    return chapters;
  }

  Future<List<String>> _gigaViewerPages(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final raw = _attr(doc.querySelector('#episode-json') ?? dom.Element.tag('div'), 'data-value');
    if (raw != null && raw.isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map && parsed['readableProduct'] is Map) {
          final pages = (parsed['readableProduct'] as Map)['page'];
          if (pages is List) {
            final images = [
              for (final page in pages)
                if (page is Map && _absolute('${page['src'] ?? ''}', site.base).isNotEmpty)
                  _absolute('${page['src'] ?? ''}', site.base),
            ];
            if (images.isNotEmpty) return images;
          }
        }
      } catch (_) {
        // No usable blob — read the page instead.
      }
    }
    final pages = <String>[];
    for (final img in doc.querySelectorAll('img[src*="/books/"], .page-image img, img.js-page-image')) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  // ── FoOlSlide ─────────────────────────────────────────────────────────────

  List<SiteMangaCard> _foOlSlideCardsFrom(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final card in doc.querySelectorAll('.list .element')) {
      final anchor = card.querySelector('.title a');
      if (anchor == null) continue;
      final link = _absolute(_attr(anchor, 'href'), base);
      final title = _clean(anchor.text);
      if (link.isEmpty || title.isEmpty || !seen.add(link)) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(card, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _foOlSlideList(MangaSite site, String list, int page) async {
    final path = list == 'Directory' ? 'directory' : 'latest';
    return _foOlSlideCardsFrom(await _page(site, '${site.base}/$path/$page/'), site.base);
  }

  Future<List<SiteMangaCard>> _foOlSlideSearch(MangaSite site, String query, int page) async {
    if (page > 1) return const [];
    try {
      return _foOlSlideCardsFrom(_parseHtml(await _textPost('${site.base}/search/', {'search': query})), site.base);
    } catch (_) {
      return const [];
    }
  }

  Future<List<SiteChapterLink>> _foOlSlideChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final chapters = <SiteChapterLink>[];
    final seen = <String>{};
    for (final row in doc.querySelectorAll('.list .element, .chapter-list .element, #chapterlist li')) {
      final anchor = row.querySelector('.title a, a[href*="/series/"]');
      if (anchor == null) continue;
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      var title = _clean(anchor.text);
      if (title.isEmpty) title = _clean(row.querySelector('.title')?.text);
      chapters.add(SiteChapterLink(url: link, title: title.isEmpty ? 'Chapter' : title, number: chapterNumberOf(title, link)));
    }
    return chapters;
  }

  static List<String> foOlSlidePagesFromHtml(String html, String base) {
    final declared = RegExp(r'var\s+pages\s*=\s*\[([\s\S]*?)\]').firstMatch(html)?.group(1);
    if (declared != null) {
      final images = [
        for (final match in RegExp(r'''["']([^"']+)["']''').allMatches(declared))
          if (_absolute(match.group(1)!.trim(), base).isNotEmpty) _absolute(match.group(1)!.trim(), base),
      ];
      if (images.isNotEmpty) return images;
    }
    final doc = _parseHtml(html);
    final pages = <String>[];
    for (final img in doc.querySelectorAll('img.open, .web_pictures img.web_img')) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  Future<List<String>> _foOlSlidePages(MangaSite site, String url) async {
    final html = await _text(site, url, headers: const {'Cookie': 'adult=true'});
    final pages = foOlSlidePagesFromHtml(html, site.base);
    if (pages.isNotEmpty) return pages;
    // An adult chapter shows a question first, and its answer is a field.
    final answer = await _textPost(url, {'adult': 'true'});
    return foOlSlidePagesFromHtml(answer, site.base);
  }

  // ── Guya ──────────────────────────────────────────────────────────────────

  Future<List<SiteMangaCard>> _guyaAll(MangaSite site) async {
    final body = await _json(site, '${site.base}/api/get_all_series/');
    if (body is! Map) return const [];
    final out = <SiteMangaCard>[];
    body.forEach((title, value) {
      if (value is! Map) return;
      final slug = value['slug'];
      if (slug == null || '$slug'.isEmpty) return;
      final url = '${site.base}/read/manga/$slug/';
      final cover = value['cover'] != null ? _absolute('${value['cover']}', site.base) : '';
      out.add(SiteMangaCard(
        id: url,
        url: url,
        title: '$title',
        cover: cover.isEmpty ? null : cover,
        author: value['author'] is String ? value['author'] as String : null,
      ));
    });
    return out;
  }

  Future<List<SiteChapterLink>> _guyaChapters(MangaSite site, String url) async {
    final slug = RegExp(r'/read/manga/([^/]+)').firstMatch(url)?.group(1);
    if (slug == null) return const [];
    final body = await _json(site, '${site.base}/api/series/$slug/');
    if (body is! Map) return const [];
    final chapters = body['chapters'];
    if (chapters is! Map) return const [];
    final out = <SiteChapterLink>[];
    final numbers = chapters.keys.map((k) => '$k').toList()
      ..sort((a, b) => (double.tryParse(a) ?? 0).compareTo(double.tryParse(b) ?? 0));
    for (final number in numbers) {
      final entry = chapters[number];
      if (entry is! Map || entry['groups'] is! Map) continue;
      for (final group in (entry['groups'] as Map).keys) {
        out.add(SiteChapterLink(
          url: '${site.base}/read/manga/$slug/$number/1/#$group',
          title: 'Chapter $number',
          number: double.tryParse(number),
        ));
      }
    }
    return out;
  }

  Future<List<String>> _guyaPages(MangaSite site, String url) async {
    final match = RegExp(r'/read/manga/([^/]+)/([^/]+)/\d+/#(.+)$').firstMatch(url);
    if (match == null) return const [];
    final slug = match.group(1)!;
    final number = match.group(2)!;
    final group = match.group(3)!;
    final body = await _json(site, '${site.base}/api/series/$slug/');
    if (body is! Map || body['chapters'] is! Map) return const [];
    final chapter = (body['chapters'] as Map)[number];
    if (chapter is! Map) return const [];
    final folder = chapter['folder'] ?? '';
    final groups = chapter['groups'];
    if (groups is! Map) return const [];
    final files = groups[group];
    if (files is! List) return const [];
    return [
      for (final file in files)
        _absolute('${site.base}/media/manga/$slug/chapters/$folder/$group/$file', site.base),
    ].where((u) => u.isNotEmpty).toList();
  }

  // ── MangaPark ─────────────────────────────────────────────────────────────

  List<SiteMangaCard> _mangaParkCards(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('.original a[href]')) {
      final link = _absolute(_attr(anchor, 'href'), base);
      if (link.isEmpty || !seen.add(link)) continue;
      final card = _closest(anchor, const {'div', 'li', 'article'});
      var title = _clean(anchor.text);
      if (title.isEmpty) title = _clean(_attr(anchor, 'title'));
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(card ?? anchor, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _mangaParkList(MangaSite site, String list, int page) async {
    final sort = list == 'Popular' ? 'views' : 'update';
    return _mangaParkCards(await _page(site, '${site.base}/search?sort=$sort&page=$page'), site.base);
  }

  Future<List<SiteMangaCard>> _mangaParkSearch(MangaSite site, String query, int page) async {
    return _mangaParkCards(
        await _page(site, '${site.base}/search?q=${Uri.encodeQueryComponent(query)}&page=$page'), site.base);
  }

  Future<List<SiteChapterLink>> _mangaParkChapters(MangaSite site, String url) async {
    final out = <SiteChapterLink>[];
    final seen = <String>{};
    var offset = 0;
    for (var guard = 0; guard < 40; guard += 1) {
      final doc = await _page(site, '$url/chapters?lang=EN&offset=$offset', headers: {'Referer': url});
      for (final row in doc.querySelectorAll('li.item')) {
        final anchor = row.querySelector('a[href]');
        if (anchor == null) continue;
        final link = _absolute(_attr(anchor, 'href'), site.base);
        if (link.isEmpty || !seen.add(link)) continue;
        final label = _clean(row.querySelector('a span')?.text);
        final title = label.isNotEmpty ? label : _clean(_attr(anchor, 'title'));
        final declared = double.tryParse(_attr(row, 'data-number') ?? '');
        out.add(SiteChapterLink(
          url: link,
          title: title.isEmpty ? 'Chapter' : title,
          number: declared ?? chapterNumberOf(title, link),
        ));
      }
      final meta = doc.querySelector('span.chapter-batch-meta');
      if (_attr(meta ?? dom.Element.tag('span'), 'data-has-more') != 'true') break;
      offset = int.tryParse(_attr(meta!, 'data-next-offset') ?? '') ?? offset + 200;
    }
    return out;
  }

  Future<List<String>> _mangaParkPages(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final pages = <String>[];
    for (final img in doc.querySelectorAll('section.chapter-reader img')) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  // ── Flame Comics ──────────────────────────────────────────────────────────

  static const _flameCdn = 'https://cdn.flamecomics.xyz/uploads/images/series';

  Future<Map<String, dynamic>> _flamePageProps(MangaSite site, String url) async {
    final html = await _text(site, url);
    final blob = RegExp(r'<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)</script>').firstMatch(html)?.group(1);
    if (blob == null) throw const MangaSiteException('This site changed its pages.');
    final parsed = jsonDecode(blob);
    if (parsed is! Map || parsed['props'] is! Map) return {};
    final pageProps = (parsed['props'] as Map)['pageProps'];
    return pageProps is Map ? Map<String, dynamic>.from(pageProps) : {};
  }

  SiteMangaCard _flameCard(dynamic series, String base) {
    final map = series is Map ? series : const {};
    final id = '${map['series_id'] ?? ''}';
    final cover = map['cover'] != null ? '$_flameCdn/$id/${map['cover']}?${map['last_edit'] ?? ''}' : '';
    final author = map['author'] is List ? (map['author'] as List).join(', ') : null;
    return SiteMangaCard(
      id: '$base/series/$id',
      url: '$base/series/$id',
      title: '${map['title'] ?? ''}',
      cover: cover.isEmpty ? null : cover,
      author: author,
    );
  }

  Future<List<SiteMangaCard>> _flameAll(MangaSite site) async {
    final props = await _flamePageProps(site, '${site.base}/browse');
    final series = props['series'] is List ? props['series'] as List : const [];
    return series.map((s) => _flameCard(s, site.base)).where((c) => c.title.isNotEmpty).toList();
  }

  Future<List<SiteMangaCard>> _flameList(MangaSite site, String list, int page) async {
    if (page > 1) return const [];
    final props = await _flamePageProps(site, '${site.base}/browse');
    final series = [...(props['series'] is List ? props['series'] as List : const [])];
    if (list == 'Popular') {
      series.sort((a, b) => ((a is Map ? num.tryParse('${a['popularityRank'] ?? 1e9}') ?? 1e9 : 1e9))
          .compareTo((b is Map ? num.tryParse('${b['popularityRank'] ?? 1e9}') ?? 1e9 : 1e9)));
    } else {
      series.sort((a, b) => ((b is Map ? num.tryParse('${b['last_edit'] ?? 0}') ?? 0 : 0))
          .compareTo((a is Map ? num.tryParse('${a['last_edit'] ?? 0}') ?? 0 : 0)));
    }
    return series.map((s) => _flameCard(s, site.base)).where((c) => c.title.isNotEmpty).toList();
  }

  Future<List<SiteChapterLink>> _flameChapters(MangaSite site, String url) async {
    final props = await _flamePageProps(site, url);
    final chapters = props['chapters'] is List ? props['chapters'] as List : const [];
    return [
      for (final entry in chapters)
        if (entry is Map)
          SiteChapterLink(
            url: '${site.base}/series/${entry['series_id']}/${entry['token']}',
            title: 'Chapter ${entry['chapter']}',
            number: double.tryParse('${entry['chapter']}'),
          ),
    ];
  }

  Future<List<String>> _flamePages(MangaSite site, String url) async {
    final props = await _flamePageProps(site, url);
    final chapter = props['chapter'] is Map ? props['chapter'] as Map : const {};
    final images = chapter['images'] is Map ? chapter['images'] as Map : const {};
    final keys = images.keys.map((k) => int.tryParse('$k')).whereType<int>().toList()..sort();
    final urls = [
      for (final key in keys)
        '$_flameCdn/${chapter['series_id']}/${chapter['token']}/${(images['$key'] is Map) ? (images['$key'] as Map)['name'] : ''}?${chapter['release_date'] ?? ''}',
    ];
    return urls.where((u) => !u.contains('undefined')).toList();
  }

  // ── MangaBats ─────────────────────────────────────────────────────────────

  static final _mangaBatsSeries = RegExp(r'^https://[^/]+/manga/[^/?#]+$');

  List<SiteMangaCard> _mangaBatsCards(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    for (final row in doc.querySelectorAll('.list-comic-item-wrap, .story_item, .search-story-item')) {
      final anchor = row.querySelector('h3 a[href], a.list-story-item[href], a[href*="/manga/"]');
      if (anchor == null) continue;
      final link = _absolute(_attr(anchor, 'href'), base);
      if (link.isEmpty || !_mangaBatsSeries.hasMatch(link)) continue;
      final title = _clean(_attr(anchor, 'title')).isNotEmpty
          ? _clean(_attr(anchor, 'title'))
          : _clean(anchor.text).isNotEmpty
              ? _clean(anchor.text)
              : _clean(row.querySelector('h3')?.text).isNotEmpty
                  ? _clean(row.querySelector('h3')?.text)
                  : _clean(_attr(row.querySelector('img') ?? dom.Element.tag('img'), 'alt'));
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(row, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _mangaBatsList(MangaSite site, String list, int page) async {
    final kind = list == 'Popular' ? 'hot-manga' : list == 'New' ? 'new-manga' : 'latest-manga';
    return _mangaBatsCards(await _page(site, '${site.base}/manga-list/$kind?page=$page'), site.base);
  }

  Future<List<SiteMangaCard>> _mangaBatsSearch(MangaSite site, String query, int page) async {
    final slug = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
    return _mangaBatsCards(await _page(site, '${site.base}/search/story/$slug?page=$page'), site.base);
  }

  Future<List<SiteChapterLink>> _mangaBatsChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final out = <SiteChapterLink>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('.chapter-list a[href], .row-content-chapter a[href], a[href*="/chapter-"]')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      final title = _clean(anchor.text).isNotEmpty ? _clean(anchor.text) : _clean(_attr(anchor, 'title'));
      out.add(SiteChapterLink(url: link, title: title.isEmpty ? 'Chapter' : title, number: chapterNumberOf(title, link)));
    }
    return out;
  }

  Future<List<String>> _mangaBatsPages(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final pages = <String>[];
    for (final img in doc.querySelectorAll(
        '.container-chapter-reader img, .reading-chapter-container img, .chapter-content img')) {
      final src = _attr(img, 'src') ?? _attr(img, 'data-src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  // ── MangaKatana ───────────────────────────────────────────────────────────

  static final _mangaKatanaSeries = RegExp(r'^https://[^/]*mangakatana[^/]*/manga/[^/?#]+\.\d+$');

  List<SiteMangaCard> _mangaKatanaCards(dom.Document doc, String base, {required bool searchStyle}) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    final anchors = searchStyle
        ? doc.querySelectorAll('a[href]')
        : doc.querySelectorAll('#book_list a[href], .book_list a[href]');
    for (final anchor in anchors) {
      final link = _absolute(_attr(anchor, 'href'), base);
      if (link.isEmpty || !_mangaKatanaSeries.hasMatch(link) || !seen.add(link)) continue;
      final row = _closest(anchor, const {'div', 'li'});
      final heading = row?.querySelector('h3 a');
      var title = _clean(heading?.text);
      if (title.isEmpty) title = _clean(_attr(anchor, 'title'));
      if (title.isEmpty) title = _clean(anchor.text);
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(row ?? anchor, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _mangaKatanaList(MangaSite site, String list, int page) async {
    final leaf = list == 'New' ? 'new-manga' : 'latest';
    final url = '${site.base}/$leaf${page > 1 ? '/page/$page' : ''}';
    return _mangaKatanaCards(await _page(site, url), site.base, searchStyle: false);
  }

  Future<List<SiteMangaCard>> _mangaKatanaSearch(MangaSite site, String query, int page) async {
    final url = '${site.base}${page > 1 ? '/page/$page' : ''}?search=${Uri.encodeQueryComponent(query)}&search_by=book_name';
    return _mangaKatanaCards(await _page(site, url), site.base, searchStyle: true);
  }

  Future<List<SiteChapterLink>> _mangaKatanaChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final out = <SiteChapterLink>[];
    for (final anchor in doc.querySelectorAll('.chapters tr .chapter a')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty) continue;
      final title = _clean(anchor.text);
      out.add(SiteChapterLink(url: link, title: title.isEmpty ? 'Chapter' : title, number: chapterNumberOf(title, link)));
    }
    return out;
  }

  static List<String> mangaKatanaPagesFromHtml(String html, String base) {
    final name = RegExp(r"data-src',\s*(\w+)\[i\]").firstMatch(html)?.group(1);
    if (name == null) return const [];
    final list = RegExp('var\\s+$name\\s*=\\s*\\[(.*?)\\];', dotAll: true).firstMatch(html)?.group(1) ?? '';
    return [
      for (final match in RegExp(r"'([^']+)'").allMatches(list))
        if (_absolute(match.group(1), base).isNotEmpty) _absolute(match.group(1), base),
    ];
  }

  Future<List<String>> _mangaKatanaPages(MangaSite site, String url) async {
    return mangaKatanaPagesFromHtml(await _text(site, url), site.base);
  }

  // ── MangaTown ─────────────────────────────────────────────────────────────

  static final _mangaTownSeries = RegExp(r'^https://[^/]*mangatown[^/]*/manga/[^/?#]+/$');

  Future<List<SiteMangaCard>> _mangaTownCards(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('.manga_pic_list a[href]')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !_mangaTownSeries.hasMatch(link) || !seen.add(link)) continue;
      final title = _clean(_attr(anchor, 'title')).isNotEmpty ? _clean(_attr(anchor, 'title')) : _clean(anchor.text);
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(
          id: link, url: link, title: title, cover: _imageOf(_closest(anchor, const {'li', 'div'}) ?? anchor, site.base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _mangaTownList(MangaSite site, String list, int page) async {
    final leaf = list == 'Popular' ? 'hot' : 'latest';
    return _mangaTownCards(site, '${site.base}/$leaf/${page > 1 ? '$page.htm' : ''}');
  }

  Future<List<SiteMangaCard>> _mangaTownSearch(MangaSite site, String query, int page) async {
    return _mangaTownCards(site, '${site.base}/search?name=${Uri.encodeQueryComponent(query)}&page=$page');
  }

  Future<List<SiteChapterLink>> _mangaTownChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final out = <SiteChapterLink>[];
    for (final anchor in doc.querySelectorAll('ul.chapter_list li a')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty) continue;
      final number = double.tryParse(RegExp(r'/c(\d+(?:\.\d+)?)').firstMatch(link)?.group(1) ?? '');
      final cleaned = link.split('/c').last.split('/').first.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      out.add(SiteChapterLink(url: link, title: 'Chapter $cleaned', number: number));
    }
    return out;
  }

  Future<List<String>> _mangaTownPages(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final strip = <String>[];
    for (final img in doc.querySelectorAll('#viewer img.image')) {
      final src = _attr(img, 'src') ?? '';
      final full = _absolute(src, site.base);
      if (full.isNotEmpty && !strip.contains(full)) strip.add(full);
    }
    if (strip.length > 1) return strip;
    final count = doc
        .querySelectorAll('.page_select select option')
        .where((option) => !_clean(option.text).toLowerCase().contains('featured'))
        .length;
    if (count == 0) return strip;
    final dir = url.substring(0, url.lastIndexOf('/') + 1);
    return List.generate(count, (index) => '$dir${index + 1}.html');
  }

  // ── FoxHere ───────────────────────────────────────────────────────────────

  static final _foxSeries = RegExp(r'^/manga/[^/?#]+/$');

  List<SiteMangaCard> _foxCards(dom.Document doc, String base, {bool search = false}) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    final selector = search
        ? '.line-list a[href], .manga-list-4 a[href]'
        : '.manga-list-4 a[href], .line-list a[href], .ranking-list a[href], .container a[href]';
    for (final anchor in doc.querySelectorAll(selector)) {
      final link = _absolute(_attr(anchor, 'href'), base);
      if (link.isEmpty) continue;
      final path = Uri.parse(link).path;
      if (!_foxSeries.hasMatch(path) || !seen.add(link)) continue;
      final row = _closest(anchor, const {'li', 'div'});
      var title = _clean(_attr(anchor, 'title'));
      if (!search && title.isEmpty) title = _clean(row?.querySelector('.manga-list-4-item-title, .title, p')?.text);
      if (title.isEmpty) title = _clean(anchor.text);
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(row ?? anchor, base)));
      if (search) seen.add(link);
    }
    return out;
  }

  Future<List<SiteMangaCard>> _foxList(MangaSite site, String list, int page) async {
    if (list == 'Popular') {
      if (page > 1) return const [];
      return _foxCards(await _page(site, '${site.base}/ranking/'), site.base);
    }
    final url = site.base.contains('fanfox')
        ? '${site.base}/releases/${page > 1 ? '$page.html' : ''}'
        : '${site.base}/latest/${page > 1 ? '$page/' : ''}';
    return _foxCards(await _page(site, url), site.base);
  }

  Future<List<SiteMangaCard>> _foxSearch(MangaSite site, String query, int page) async {
    return _foxCards(
        await _page(site, '${site.base}/search?title=${Uri.encodeQueryComponent(query)}&page=$page'), site.base,
        search: true);
  }

  Future<List<SiteChapterLink>> _foxChapters(MangaSite site, String url) async {
    final doc = await _page(site, url);
    final out = <SiteChapterLink>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('.detail-main-list li a, #chapterlist li a')) {
      final link = _absolute(_attr(anchor, 'href'), site.base);
      if (link.isEmpty || !seen.add(link)) continue;
      final label = _clean(anchor.querySelector('.title3, .detail-main-list-main p')?.text);
      final title = label.isNotEmpty ? label : _clean(_attr(anchor, 'title'));
      final number = double.tryParse(RegExp(r'/c(\d+(?:\.\d+)?)').firstMatch(link)?.group(1) ?? '');
      out.add(SiteChapterLink(
        url: link,
        title: title.isNotEmpty ? title : 'Chapter ${number == null ? '' : _trimNum(number)}'.trim(),
        number: number,
      ));
    }
    return out;
  }

  /// A FoxHere chapter's pictures: `chapterfun.ashx` answers packed JavaScript
  /// per page, and the picture names are the `pvalue` array inside it.
  Future<List<String>> _foxPages(MangaSite site, String url) async {
    final html = await _text(site, url);
    final chapterId = RegExp(r'var\s+chapterid\s*=\s*(\d+)').firstMatch(html)?.group(1);
    final count = int.tryParse(RegExp(r'var\s+imagecount\s*=\s*(\d+)').firstMatch(html)?.group(1) ?? '');
    if (chapterId == null || count == null || count <= 0) return const [];
    final key = RegExp(r'id="dm5_key"[^>]*value="([^"]*)"').firstMatch(html)?.group(1) ?? '';
    final dir = url.substring(0, url.lastIndexOf('/') + 1);
    final pages = <String>[];
    for (var page = 1; page <= count; page += 1) {
      String script;
      try {
        script = await _text(site, '${dir}chapterfun.ashx?cid=$chapterId&page=$page&key=$key', headers: {
          'Referer': url,
          'X-Requested-With': 'XMLHttpRequest',
        });
      } catch (_) {
        break;
      }
      final unpacked = unpackJs(script) ?? '';
      final prefix = RegExp(r'var\s+pix\s*=\s*"([^"]*)"').firstMatch(unpacked)?.group(1) ?? '';
      final first = RegExp(r'pvalue\[i\]\s*=\s*"([^"]*)"\s*\+\s*pvalue\[i\]').firstMatch(unpacked)?.group(1);
      final list = RegExp(r'var\s+pvalue\s*=\s*\[([^\]]*)\]').firstMatch(unpacked)?.group(1) ?? '';
      final names = [
        for (final match in RegExp(r'"((?:[^"\\]|\\.)*)"').allMatches(list)) match.group(1) ?? '',
      ];
      if (names.isEmpty) continue;
      final full = _absolute('${first ?? prefix}${names[0]}', site.base);
      if (full.isNotEmpty && !pages.contains(full)) pages.add(full);
    }
    return pages;
  }

  // ── MangaHubSite ──────────────────────────────────────────────────────────

  static final _mangaHubSeries = RegExp(r'^/manga/[^/?#]+$');

  Future<({String access, String code})> _mangaHubPrepare(MangaSite site) async {
    final cached = _hubReady[site.base];
    if (cached != null) return cached;
    final response = await _fetch(site, site.base);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MangaSiteException('MangaHub answered ${response.statusCode}.');
    }
    final access = mangaHubAccess(response.headers['set-cookie']);
    if (access == null) throw const MangaSiteException('This MangaHub mirror gave no access to its library.');
    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    final bundle = RegExp(r'src="(/assets/client[^"]*)"').firstMatch(html)?.group(1);
    if (bundle == null) throw const MangaSiteException('This MangaHub mirror changed its pages.');
    final script = await _fetch(site, _absolute(bundle, site.base), timeoutSeconds: 20);
    final code = mangaHubDataSourceKey(utf8.decode(script.bodyBytes, allowMalformed: true), site.base);
    if (code == null) throw const MangaSiteException("This MangaHub mirror's library could not be found.");
    final ready = (access: access, code: code);
    _hubReady[site.base] = ready;
    return ready;
  }

  Future<Map<String, dynamic>> _mangaHubQuery(
      MangaSite site, ({String access, String code}) ready, String query) async {
    final url = '${site.base}/graphql?query=${Uri.encodeQueryComponent(query)}';
    final response = await _fetch(site, url, headers: {'x-mhub-access': ready.access});
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MangaSiteException('MangaHub answered ${response.statusCode}.');
    }
    final Object? parsed;
    try {
      parsed = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const MangaSiteException('MangaHub answered no JSON.');
    }
    if (parsed is! Map) throw const MangaSiteException('MangaHub answered no JSON.');
    final errors = parsed['errors'];
    if (errors is List && errors.isNotEmpty) {
      final message = errors.first is Map ? (errors.first as Map)['message'] : null;
      throw MangaSiteException('${message ?? 'MangaHub refused the query.'}');
    }
    final data = parsed['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  List<SiteMangaCard> _mangaHubCards(dom.Document doc, String base) {
    final out = <SiteMangaCard>[];
    final seen = <String>{};
    for (final anchor in doc.querySelectorAll('a[href*="/manga/"]')) {
      final link = _absolute(_attr(anchor, 'href'), base);
      if (link.isEmpty) continue;
      final path = Uri.parse(link).path;
      if (!_mangaHubSeries.hasMatch(path) || !seen.add(link)) continue;
      final row = _closest(anchor, const {'li', 'div', 'article'});
      var title = _clean(anchor.text);
      if (title.isEmpty) title = _clean(row?.querySelector('h3, h4, .title')?.text);
      if (title.isEmpty) title = _clean(_attr(anchor, 'title'));
      if (title.isEmpty) continue;
      out.add(SiteMangaCard(id: link, url: link, title: title, cover: _imageOf(row ?? anchor, base)));
    }
    return out;
  }

  Future<List<SiteMangaCard>> _mangaHubList(MangaSite site, String list, int page) async {
    final leaf = list == 'Popular' ? 'popular' : 'updates';
    return _mangaHubCards(
        await _page(site, '${site.base}/$leaf${page > 1 ? '?page=$page' : ''}'), site.base);
  }

  Future<List<SiteMangaCard>> _mangaHubSearch(MangaSite site, String query, int page) async {
    final url = '${site.base}/search?q=${Uri.encodeQueryComponent(query)}${page > 1 ? '&page=$page' : ''}';
    return _mangaHubCards(await _page(site, url), site.base);
  }

  Future<List<SiteChapterLink>> _mangaHubChapters(MangaSite site, String url) async {
    final ready = await _mangaHubPrepare(site);
    final slug = RegExp(r'/manga/([^/?#]+)').firstMatch(url)?.group(1);
    if (slug == null) return const [];
    final query =
        '{ manga(x: ${ready.code}, slug: ${jsonEncode(slug)}) { title, image, author, status, genres, description, chapters { number, title } } }';
    final data = await _mangaHubQuery(site, ready, query);
    final series = data['manga'];
    if (series is! Map) throw const MangaSiteException('This MangaHub mirror does not have that series any more.');
    final rows = series['chapters'] is List ? series['chapters'] as List : const [];
    return [
      for (final chapter in rows)
        if (chapter is Map)
          SiteChapterLink(
            url: '${site.base}/chapter/$slug/chapter-${chapter['number']}',
            title: 'Chapter ${chapter['number']}',
            number: double.tryParse('${chapter['number']}'),
          ),
    ].where((c) => c.url.contains('chapter-') && !c.url.endsWith('chapter-')).toList();
  }

  Future<List<String>> _mangaHubPages(MangaSite site, String url) async {
    final match = RegExp(r'/chapter/([^/?#]+)/chapter-([^/?#]+)').firstMatch(url);
    if (match == null) return const [];
    final slug = match.group(1)!;
    final number = match.group(2)!;
    final ready = await _mangaHubPrepare(site);
    final warm = '{ manga(x: ${ready.code}, slug: ${jsonEncode(slug)}) { title } }';
    final query = '{ chapter(x: ${ready.code}, slug: ${jsonEncode(slug)}, number: $number) { pages } }';
    final result = await _mangaHubQuery(site, ready, query);
    var raw = '${result['chapter'] is Map ? (result['chapter'] as Map)['pages'] ?? '' : ''}';
    final parts = sealedParts(raw);
    if (parts != null) raw = await _mangaHubOpen(site, ready, parts, warm);
    return mangaHubPageUrls(raw);
  }

  Future<String> _mangaHubOpen(
      MangaSite site, ({String access, String code}) ready, List<String> parts, String warm) async {
    Future<bool> fetchKey() async {
      final response = await _fetch(site, '${site.base}/api/chapter-crypto', headers: {
        'x-mhub-access': ready.access,
        'Accept': 'application/json',
      });
      if (response.statusCode == 409) return false;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MangaSiteException('MangaHub gave no key (${response.statusCode}).');
      }
      final parsed = jsonDecode(utf8.decode(response.bodyBytes));
      if (parsed is! Map || parsed['keyId'] == null || parsed['key'] == null) return false;
      _hubKeys['${parsed['keyId']}'] = base64UrlBytes('${parsed['key']}');
      return true;
    }

    var key = _hubKeys[parts[2]];
    if (key == null) {
      if (!await fetchKey()) {
        await _mangaHubQuery(site, ready, warm);
        if (!await fetchKey()) throw const MangaSiteException('MangaHub gave no key for this chapter.');
      }
      key = _hubKeys[parts[2]];
    }
    if (key == null) throw const MangaSiteException('MangaHub gave no key for this chapter.');
    return openSealedList(key, parts);
  }

  // ── MANGA Plus ────────────────────────────────────────────────────────────

  static const _mpWebApi = 'https://jumpg-webapi.tokyo-cdn.com/api';
  static const _mpAppApi = 'https://jumpg-api.tokyo-cdn.com/api';
  static const _mpUserAgent = 'okhttp/4.12.0';
  static const _mpCallGap = Duration(milliseconds: 700);

  DateTime _mpLastAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _mpQueue = Future.value();
  String? _mpSecret;
  List<MangaPlusTitle>? _titlesCache;
  DateTime _titlesAt = DateTime.fromMillisecondsSinceEpoch(0);

  static final Random _mpRandom = Random.secure();

  static String _mpNewSession() {
    String h(int n) => List.generate(n, (_) => _mpRandom.nextInt(16).toRadixString(16)).join();
    return '${h(8)}-${h(4)}-4${h(3)}-a${h(3)}-${h(12)}';
  }

  Future<({List<PbField> fields, String token, int status})> _mpRequest(
    String method,
    String base,
    String path,
    Map<String, String> params, {
    Map<String, String> extra = const {},
  }) {
    final completer = Completer<({List<PbField> fields, String token, int status})>();
    final previous = _mpQueue;
    _mpQueue = previous.then((_) async {
      try {
        final wait = _mpCallGap - DateTime.now().difference(_mpLastAt);
        if (wait > Duration.zero) await Future.delayed(wait);
        _mpLastAt = DateTime.now();
        final query = <String, String>{'os': 'android', 'os_ver': '36', 'app_ver': '250', ...params};
        if (base == _mpAppApi && (_mpSecret ?? '').isNotEmpty) query['secret'] = _mpSecret!;
        final uri = Uri.parse('$base/$path').replace(queryParameters: query);
        final request = http.Request(method, uri);
        request.headers.addAll({
          'User-Agent': _mpUserAgent,
          'Accept': '*/*',
          ...extra,
        });
        final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
        final response = await http.Response.fromStream(streamed);
        final fields = pbRead(response.bodyBytes);
        final cookie = response.headers['set-cookie'] ?? '';
        final token = RegExp(r'plus_vw_token=([^;,\s]+)').firstMatch(cookie)?.group(1) ?? '';
        final error = pbOne(fields, 2);
        if (error != null || response.statusCode != 200) {
          final message = error != null ? _mpErrorText(pbMessage(error)) : '';
          if (message.contains('10522')) throw const MangaSiteException('MANGA Plus asks to wait a few minutes.');
          if (message.contains('11301') || message.contains('11302')) {
            throw const MangaSiteException('This chapter needs a MANGA Plus subscription.');
          }
          if (message.contains('11012') || message.contains('10521')) throw const _MangaPlusStaleSecret();
          throw MangaSiteException(message.isNotEmpty ? message : 'MANGA Plus answered ${response.statusCode}.');
        }
        completer.complete((fields: fields, token: token, status: response.statusCode));
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  static String _mpErrorText(List<PbField> fields) => [
        ...pbAll(fields, 2),
        ...pbAll(fields, 5),
      ].map((field) {
        final message = pbMessage(field);
        return '${pbString(message, 1)} ${pbString(message, 2)}'.trim();
      }).join(' ').trim();

  Future<void> _mpEnsureSecret() async {
    if ((_mpSecret ?? '').isNotEmpty) return;
    final device = crypto.md5
        .convert(utf8.encode(List.generate(8, (_) => _mpRandom.nextInt(256).toRadixString(16).padLeft(2, '0')).join()))
        .toString();
    final answer = await _mpRequest('PUT', _mpAppApi, 'register', {
      'device_token': device,
      'security_key': crypto.md5.convert(utf8.encode('${device}4Kin9vGg')).toString(),
    });
    final value = pbString(pbMessage(pbOne(answer.fields, 2)), 1);
    if (value.isEmpty) throw const MangaSiteException("MANGA Plus didn't register this device.");
    _mpSecret = value;
  }

  Future<({List<PbField> fields, String token, int status})> _mpAppCall(
      String path, Map<String, String> params) async {
    await _mpEnsureSecret();
    try {
      return await _mpRequest('GET', _mpAppApi, path, params);
    } on _MangaPlusStaleSecret {
      _mpSecret = null;
      await _mpEnsureSecret();
      return _mpRequest('GET', _mpAppApi, path, params);
    }
  }

  Future<List<MangaPlusTitle>> _mpTitles() async {
    if (_titlesCache != null && DateTime.now().difference(_titlesAt) < const Duration(minutes: 30)) {
      return _titlesCache!;
    }
    final answer = await _mpRequest('GET', _mpWebApi, 'title_list/allV2', const {}, extra: {
      'Origin': 'https://mangaplus.shueisha.co.jp',
      'Referer': 'https://mangaplus.shueisha.co.jp/',
      'SESSION-TOKEN': _mpNewSession(),
    });
    final titles = parseMangaPlusTitles(answer.fields.isNotEmpty ? _encodePbFields(answer.fields) : Uint8List(0));
    if (titles.isNotEmpty) {
      _titlesCache = titles;
      _titlesAt = DateTime.now();
    }
    return titles;
  }

  Future<List<SiteMangaCard>> _mangaPlusCards(MangaSite site, String list, String query) async {
    final titles = await _mpTitles();
    final needle = query.trim().toLowerCase();
    final matching = needle.isNotEmpty
        ? titles.where((t) => t.title.toLowerCase().contains(needle) || t.author.toLowerCase().contains(needle)).toList()
        : list == 'Popular'
            ? ([...titles]..sort((a, b) => b.order.compareTo(a.order)))
            : titles;
    return [
      for (final title in matching)
        SiteMangaCard(
          id: '${site.base}/titles/${title.id}',
          url: '${site.base}/titles/${title.id}',
          title: title.title,
          cover: title.cover,
          author: title.author.isEmpty ? null : title.author,
        ),
    ];
  }

  Future<List<SiteChapterLink>> _mangaPlusChaptersOf(MangaSite site, String url) async {
    final titleId = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    if (titleId.isEmpty) return const [];
    final answer = await _mpAppCall('title_detailV3', {'title_id': titleId});
    final view = pbMessage(pbOne(pbMessage(pbOne(answer.fields, 8)), 1));
    return parseMangaPlusChapters(view, site.base);
  }

  Future<SitePagesResult> _mangaPlusPagesOf(String url) async {
    final chapterId = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
    if (chapterId.isEmpty) return const SitePagesResult([]);
    final answer = await _mpAppCall('manga_viewer_v3', {
      'chapter_id': chapterId,
      'split': 'no',
      'img_quality': 'super_high',
      'ticket_reading': 'no',
      'free_reading': 'no',
      'subscription_reading': 'yes',
      'viewer_mode': 'vertical',
    });
    final urls = parseMangaPlusPages(pbMessage(pbOne(answer.fields, 10)));
    if (answer.token.isEmpty) return SitePagesResult(urls);
    return SitePagesResult(urls, headers: {
      'User-Agent': _mpUserAgent,
      'Plus-Vw-Token': answer.token,
      'Cookie': 'plus_vw_token=${answer.token}',
    });
  }

  static String _trimNum(double value) =>
      value == value.roundToDouble() ? value.round().toString() : value.toString();
}

class _MangaPlusStaleSecret implements Exception {
  const _MangaPlusStaleSecret();
}

class MangaPlusTitle {
  final int id;
  final String title;
  final String author;
  final String? cover;
  final int order;
  const MangaPlusTitle({required this.id, required this.title, required this.author, this.cover, required this.order});
}

// ── Protobuf, read by its wire format alone ─────────────────────────────────

class PbField {
  final int n;
  final int v;
  final Uint8List? b;
  const PbField(this.n, this.v, [this.b]);
}

List<PbField> pbRead(List<int> bytes) {
  final out = <PbField>[];
  var index = 0;
  int varint() {
    var value = 0;
    var shift = 0;
    while (index < bytes.length) {
      final byte = bytes[index];
      index += 1;
      value |= (byte & 0x7f) << shift;
      if (byte < 0x80) break;
      shift += 7;
    }
    return value & 0xffffffff;
  }

  while (index < bytes.length) {
    final key = varint();
    final field = key >> 3;
    final wire = key & 7;
    if (wire == 0) {
      out.add(PbField(field, varint()));
    } else if (wire == 1) {
      index += 8;
    } else if (wire == 2) {
      final length = varint();
      if (index + length > bytes.length) return out;
      out.add(PbField(field, 0, Uint8List.fromList(bytes.sublist(index, index + length))));
      index += length;
    } else if (wire == 5) {
      index += 4;
    } else {
      return out;
    }
  }
  return out;
}

String pbText(PbField? field) {
  if (field?.b == null) return '';
  return utf8.decode(field!.b!, allowMalformed: true);
}

List<PbField> pbMessage(PbField? field) => field?.b == null ? const [] : pbRead(field!.b!);

List<PbField> pbAll(List<PbField> fields, int number) =>
    fields.where((field) => field.n == number).toList();

PbField? pbOne(List<PbField> fields, int number) {
  for (final field in fields) {
    if (field.n == number) return field;
  }
  return null;
}

String pbString(List<PbField> fields, int number) => pbText(pbOne(fields, number));

int pbNumber(List<PbField> fields, int number) => pbOne(fields, number)?.v ?? 0;

Uint8List _encodePbFields(List<PbField> fields) {
  final parts = <int>[];
  void varint(int value) {
    var rest = value & 0xffffffff;
    while (rest >= 0x80) {
      parts.add((rest & 0x7f) | 0x80);
      rest >>= 7;
    }
    parts.add(rest);
  }

  for (final field in fields) {
    if (field.b != null) {
      varint((field.n << 3) | 2);
      varint(field.b!.length);
      parts.addAll(field.b!);
    } else {
      varint((field.n << 3) | 0);
      varint(field.v);
    }
  }
  return Uint8List.fromList(parts);
}

List<MangaPlusTitle> parseMangaPlusTitles(Uint8List bytes) {
  final view = pbMessage(pbOne(pbMessage(pbOne(pbRead(bytes), 1)), 25));
  final out = <MangaPlusTitle>[];
  final seen = <int>{};
  for (final group in pbAll(view, 1)) {
    for (final entry in pbAll(pbMessage(group), 2)) {
      final fields = pbMessage(entry);
      final id = pbNumber(fields, 1);
      final title = pbString(fields, 2).trim();
      if (id == 0 || title.isEmpty || !seen.add(id)) continue;
      final cover = pbString(fields, 4).trim();
      out.add(MangaPlusTitle(
        id: id,
        title: title,
        author: pbString(fields, 3).trim(),
        cover: cover.isEmpty ? null : cover,
        order: pbNumber(fields, 6),
      ));
    }
  }
  return out;
}

List<SiteChapterLink> parseMangaPlusChapters(List<PbField> view, String base) {
  final flat = pbAll(view, 38).map(pbMessage).toList();
  final rows = flat.isNotEmpty
      ? flat
      : pbAll(view, 28).expand((group) {
          final g = pbMessage(group);
          return [2, 3, 4].expand((number) => pbAll(g, number).map(pbMessage));
        }).toList();
  final chapters = <SiteChapterLink>[];
  final seen = <int>{};
  num? last;
  for (final fields in rows) {
    final id = pbNumber(fields, 2);
    if (id == 0 || !seen.add(id)) continue;
    if (pbNumber(fields, 16) >= 2) continue;
    final name = pbString(fields, 3).trim();
    final match = RegExp(r'#?(\d+)(?:-(\d+))?').firstMatch(name);
    var number = match != null
        ? int.parse(match.group(1)!) + (match.group(2) != null ? int.parse(match.group(2)!) / 100 : 0)
        : null;
    if (number == null || (last != null && number <= last)) number = (last ?? 0) + 0.1;
    last = number;
    final rounded = (number * 100).round() / 100;
    chapters.add(SiteChapterLink(
      url: '$base/viewer/$id',
      title: match != null ? 'Chapter ${rounded == rounded.roundToDouble() ? rounded.round() : rounded}' : name,
      number: rounded.toDouble(),
    ));
  }
  return chapters;
}

List<String> parseMangaPlusPages(List<PbField> view) {
  final pages = <String>[];
  for (final entry in pbAll(view, 1)) {
    final url = pbText(pbOne(pbMessage(entry), 1));
    if (url.isNotEmpty && !pages.contains(url)) pages.add(url);
  }
  return pages;
}
