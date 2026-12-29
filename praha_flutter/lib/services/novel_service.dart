import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'js_sandbox.dart';

class NovelException implements Exception {
  final String message;
  const NovelException(this.message);
  @override
  String toString() => message;
}

/// One plugin inside a repository's list.
class NovelPluginEntry {
  final String id;
  final String name;
  final String site;
  final String? lang;
  final String? version;
  final String? icon;
  /// Absolute URL of the script.
  final String url;

  const NovelPluginEntry({
    required this.id,
    required this.name,
    required this.site,
    this.lang,
    this.version,
    this.icon,
    required this.url,
  });

  String get key => 'plugin:$url';
}

/// A repository and its plugins.
class NovelPluginRepository {
  final String repoUrl;
  final List<NovelPluginEntry> plugins;
  const NovelPluginRepository({required this.repoUrl, required this.plugins});
}

class NovelBook {
  /// The plugin's own key for the book, handed back to `parseNovel`.
  final String path;
  final String name;
  final String? cover;

  const NovelBook({required this.path, required this.name, this.cover});

  Map<String, dynamic> toJson() => {'path': path, 'name': name, 'cover': cover};

  static NovelBook? tryFromJson(Map<String, dynamic> json) {
    final path = (json['path'] as String?)?.trim();
    final name = (json['name'] as String?)?.trim();
    if (path == null || path.isEmpty || name == null || name.isEmpty) return null;
    return NovelBook(path: path, name: name, cover: json['cover'] as String?);
  }
}

class NovelChapterLink {
  final String path;
  final String name;
  final double? chapterNumber;

  const NovelChapterLink({required this.path, required this.name, this.chapterNumber});

  Map<String, dynamic> toJson() => {'path': path, 'name': name, 'number': chapterNumber};

  static NovelChapterLink? tryFromJson(Map<String, dynamic> json) {
    final path = (json['path'] as String?)?.trim();
    if (path == null || path.isEmpty) return null;
    final number = (json['number'] as num?)?.toDouble();
    return NovelChapterLink(path: path, name: (json['name'] as String?) ?? 'Chapter', chapterNumber: number);
  }
}

class NovelDetails {
  final NovelBook book;
  final String? summary;
  final String? author;
  final List<String> genres;
  final String? status;
  final List<NovelChapterLink> chapters;
  /// When the list is paged, the chapters here are page 1 of `totalPages`.
  final int? totalPages;

  const NovelDetails({
    required this.book,
    this.summary,
    this.author,
    this.genres = const [],
    this.status,
    this.chapters = const [],
    this.totalPages,
  });
}

/// Where the reader stopped: one recent entry per book, newest first.
class NovelRecent {
  final String pluginUrl;
  final String pluginName;
  final NovelBook book;
  final String chapterPath;
  final String chapterName;
  final int updatedAt;

  const NovelRecent({
    required this.pluginUrl,
    required this.pluginName,
    required this.book,
    required this.chapterPath,
    required this.chapterName,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'plugin_url': pluginUrl,
        'plugin_name': pluginName,
        'book': book.toJson(),
        'chapter_path': chapterPath,
        'chapter_name': chapterName,
        'updated_at': updatedAt,
      };

  static NovelRecent? tryFromJson(Map<String, dynamic> json) {
    final pluginUrl = json['plugin_url'] as String?;
    final bookRaw = json['book'];
    if (pluginUrl == null || bookRaw is! Map) return null;
    final book = NovelBook.tryFromJson(Map<String, dynamic>.from(bookRaw));
    if (book == null) return null;
    return NovelRecent(
      pluginUrl: pluginUrl,
      pluginName: (json['plugin_name'] as String?) ?? 'Novel',
      book: book,
      chapterPath: (json['chapter_path'] as String?) ?? '',
      chapterName: (json['chapter_name'] as String?) ?? '',
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }
}

/// LNReader's novel plugins, run in the QuickJS sandbox.
///
/// A repository is a `plugins.json` listing its plugins, and each one is a
/// single CommonJS script exporting `popularNovels`, `searchNovels`,
/// `parseNovel`, `parsePage` and `parseChapter` (as exports or top-level
/// functions). A book is `{ path, name, cover }`, a chapter
/// `{ path, name, chapterNumber }`, and a chapter's text is HTML.
class NovelService {
  NovelService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  static const String _repositoriesKey = 'praha3.novel.repos';
  static const String _recentKey = 'praha3.novel.recent';
  static const int _maxScriptBytes = 512 * 1024;

  final http.Client _http;
  final Map<String, String> _scriptCache = {};
  final Map<String, Map<String, Object?>> _storeCache = {};

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  /// A repository's `plugins.json`. A list is accepted as it comes — the
  /// reference writes it as a bare array, and some wrap it in `{plugins: []}`.
  static List<NovelPluginEntry> parsePluginList(Object? payload) {
    final rows = payload is List ? payload : (payload is Map ? payload['plugins'] : null);
    if (rows is! List) return const [];
    final out = <NovelPluginEntry>[];
    for (final raw in rows) {
      if (raw is! Map) continue;
      final id = '${raw['id'] ?? ''}'.trim();
      final name = '${raw['name'] ?? ''}'.trim();
      final url = '${raw['url'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty || url.isEmpty) continue;
      String? opt(Object? value) {
        final text = '${value ?? ''}'.trim();
        return text.isEmpty ? null : text;
      }

      out.add(NovelPluginEntry(
        id: id,
        name: name,
        url: url,
        site: '${raw['site'] ?? ''}'.trim(),
        lang: opt(raw['lang']),
        version: opt(raw['version']),
        icon: opt(raw['icon']),
      ));
    }
    return out;
  }

  static String resolvePluginUrl(String repoUrl, String scriptUrl) {
    try {
      return Uri.parse(repoUrl).resolve(scriptUrl).toString();
    } catch (_) {
      return scriptUrl;
    }
  }

  Future<String> _fetchText(String url, {int timeoutSeconds = 20}) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url)).timeout(Duration(seconds: timeoutSeconds));
    } on TimeoutException {
      throw const NovelException('The server took too long to answer.');
    } catch (_) {
      throw const NovelException('The server did not answer.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NovelException('The server answered ${response.statusCode}.');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<NovelPluginRepository> loadRepository(String repoUrl) async {
    final text = await _fetchText(repoUrl);
    Object? parsed;
    try {
      parsed = jsonDecode(text);
    } catch (_) {
      throw const NovelException('This link did not return a plugin list.');
    }
    final plugins = parsePluginList(parsed)
        .map((plugin) => NovelPluginEntry(
              id: plugin.id,
              name: plugin.name,
              url: resolvePluginUrl(repoUrl, plugin.url),
              site: plugin.site,
              lang: plugin.lang,
              version: plugin.version,
              icon: plugin.icon,
            ))
        .toList();
    if (plugins.isEmpty) throw const NovelException('That list holds no novel plugin.');
    return NovelPluginRepository(repoUrl: repoUrl, plugins: plugins);
  }

  Future<List<String>> repositories() async {
    final prefs = await _prefs;
    try {
      final raw = prefs.getString(_repositoriesKey);
      if (raw == null) return const [];
      return (jsonDecode(raw) as List).whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> addRepository(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return;
    final prefs = await _prefs;
    final list = await repositories();
    if (list.contains(clean)) return;
    prefs.setString(_repositoriesKey, jsonEncode([clean, ...list]));
  }

  Future<void> removeRepository(String url) async {
    final prefs = await _prefs;
    final list = await repositories();
    list.removeWhere((entry) => entry == url);
    prefs.setString(_repositoriesKey, jsonEncode(list));
  }

  /// Loads every added repository; one that fails is left out, not the rest.
  Future<List<NovelPluginRepository>> loadRepositories() async {
    final urls = await repositories();
    final loaded = <NovelPluginRepository>[];
    await Future.wait(urls.map((url) async {
      try {
        loaded.add(await loadRepository(url));
      } catch (_) {
        // A broken repository does not take the others down.
      }
    }));
    return loaded;
  }

  Future<List<NovelRecent>> recent() async {
    final prefs = await _prefs;
    try {
      final raw = prefs.getString(_recentKey);
      if (raw == null) return const [];
      final out = <NovelRecent>[];
      for (final entry in jsonDecode(raw) as List) {
        if (entry is Map) {
          final item = NovelRecent.tryFromJson(Map<String, dynamic>.from(entry));
          if (item != null) out.add(item);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> recordRecent(NovelRecent entry) async {
    final prefs = await _prefs;
    final list = await recent();
    list.removeWhere((item) => item.pluginUrl == entry.pluginUrl && item.book.path == entry.book.path);
    list.insert(0, entry);
    if (list.length > 12) list.removeRange(12, list.length);
    prefs.setString(_recentKey, jsonEncode([for (final item in list) item.toJson()]));
  }

  Future<String> _script(NovelPluginEntry plugin) async {
    final cached = _scriptCache[plugin.url];
    if (cached != null) return cached;
    final text = await _fetchText(plugin.url);
    if (text.length > _maxScriptBytes) {
      throw const NovelException('That script is larger than 512 KB, so it was not run.');
    }
    _scriptCache[plugin.url] = text;
    return text;
  }

  Future<Map<String, Object?>> _readStore(NovelPluginEntry plugin) async {
    final cached = _storeCache[plugin.url];
    if (cached != null) return cached;
    final prefs = await _prefs;
    try {
      final raw = prefs.getString('praha3.novel.store.${plugin.url}');
      final parsed = raw == null ? null : jsonDecode(raw);
      final map = parsed is Map ? Map<String, Object?>.from(parsed) : <String, Object?>{};
      _storeCache[plugin.url] = map;
      return map;
    } catch (_) {
      return <String, Object?>{};
    }
  }

  Future<void> _writeStore(NovelPluginEntry plugin, Map<String, Object?> store) async {
    _storeCache[plugin.url] = store;
    final prefs = await _prefs;
    try {
      prefs.setString('praha3.novel.store.${plugin.url}', jsonEncode(store));
    } catch (_) {
      // Quota: the plugin keeps its session values, they just do not survive.
    }
  }

  Future<Object?> _ask(NovelPluginEntry plugin, String entry, List<Object?> args) async {
    final code = await _script(plugin);
    final storage = await _readStore(plugin);
    final sandbox = await JsSandbox.create();
    try {
      final value = await sandbox.call(
        code,
        entry,
        args,
        storage: storage,
        globals: {'__PLUGIN_SITE': plugin.site},
      );
      if (sandbox.lastStorage.isNotEmpty) await _writeStore(plugin, sandbox.lastStorage);
      return value;
    } on JsSandboxException catch (error) {
      throw NovelException(error.message);
    } finally {
      sandbox.dispose();
    }
  }

  /// A book in a list, as a plugin writes it.
  static NovelBook? novelBook(Object? raw, String site) {
    if (raw is! Map) return null;
    final path = '${raw['path'] ?? raw['url'] ?? ''}'.trim();
    if (path.isEmpty) return null;
    final name = '${raw['name'] ?? raw['title'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final coverRaw = '${raw['cover'] ?? raw['image'] ?? ''}'.trim();
    var cover = coverRaw;
    if (coverRaw.isNotEmpty && !RegExp(r'^https?://', caseSensitive: false).hasMatch(coverRaw)) {
      final absolute = coverRaw.startsWith('//') ? 'https:$coverRaw' : coverRaw;
      try {
        cover = Uri.parse(site.isEmpty ? 'https://localhost' : site).resolve(absolute).toString();
      } catch (_) {
        cover = absolute;
      }
    }
    return NovelBook(path: path, name: name, cover: cover.isEmpty ? null : cover);
  }

  static List<NovelBook> _booksFrom(Object? value, String site) {
    if (value is! List) return const [];
    final seen = <String>{};
    final out = <NovelBook>[];
    for (final raw in value) {
      final book = novelBook(raw, site);
      if (book == null || !seen.add(book.path)) continue;
      out.add(book);
    }
    return out;
  }

  /// The plugin's latest or popular books. [latest] asks for its newest first.
  Future<List<NovelBook>> popularNovels(NovelPluginEntry plugin, {int page = 1, bool latest = false}) async {
    final value = await _ask(plugin, 'popularNovels', [
      page,
      {'showLatestNovels': latest, 'filters': <String, Object?>{}},
    ]);
    return _booksFrom(value, plugin.site);
  }

  Future<List<NovelBook>> searchNovels(NovelPluginEntry plugin, String term, {int page = 1}) async {
    final looked = term.trim();
    if (looked.isEmpty) return const [];
    final value = await _ask(plugin, 'searchNovels', [looked, page]);
    return sortByRelevance(looked, _booksFrom(value, plugin.site));
  }

  /// A book's details and its first page of chapters.
  Future<NovelDetails> novelDetails(NovelPluginEntry plugin, String path) async {
    final value = await _ask(plugin, 'parseNovel', [path]);
    if (value is! Map) throw const NovelException('This plugin answered nothing for that book.');
    final raw = Map<String, Object?>.from(value);
    final book = novelBook({...raw, 'path': raw['path'] ?? path}, plugin.site);
    if (book == null) throw const NovelException('This plugin answered no title for that book.');

    final rawChapters = raw['chapters'] is List ? raw['chapters'] as List : const [];
    final chapters = <NovelChapterLink>[];
    final seen = <String>{};
    for (final chapter in rawChapters) {
      if (chapter is! Map) continue;
      final chapterPath = '${chapter['path'] ?? ''}'.trim();
      if (chapterPath.isEmpty || !seen.add(chapterPath)) continue;
      final name = '${chapter['name'] ?? chapter['title'] ?? ''}'.trim();
      final number = double.tryParse('${chapter['chapterNumber'] ?? ''}');
      chapters.add(NovelChapterLink(
        path: chapterPath,
        name: name.isNotEmpty ? name : (number != null ? 'Chapter $number' : 'Chapter'),
        chapterNumber: number,
      ));
    }

    List<String> genres = const [];
    final genresRaw = raw['genres'];
    if (genresRaw is List) {
      genres = genresRaw.map((genre) => '$genre'.trim()).where((genre) => genre.isNotEmpty).toList();
    } else if (genresRaw is String) {
      genres = genresRaw.split(',').map((genre) => genre.trim()).where((genre) => genre.isNotEmpty).toList();
    }

    final totalPages = int.tryParse('${raw['totalPages'] ?? ''}');
    final summary = '${raw['summary'] ?? raw['description'] ?? ''}'.trim();
    final author = '${raw['author'] ?? ''}'.trim();
    final status = '${raw['status'] ?? ''}'.trim();
    return NovelDetails(
      book: book,
      summary: summary.isEmpty ? null : summary,
      author: author.isEmpty ? null : author,
      genres: genres,
      status: status.isEmpty ? null : status,
      chapters: chapters,
      totalPages: totalPages != null && totalPages > 1 ? totalPages : null,
    );
  }

  /// Chapters 2 and on, for a book whose list is paged.
  Future<List<NovelChapterLink>> chapterPage(NovelPluginEntry plugin, String path, int page) async {
    if (page < 2) return const [];
    final value = await _ask(plugin, 'parsePage', [path, '$page']);
    if (value is! Map || value['chapters'] is! List) return const [];
    final out = <NovelChapterLink>[];
    for (final chapter in value['chapters'] as List) {
      if (chapter is! Map) continue;
      final chapterPath = '${chapter['path'] ?? ''}'.trim();
      if (chapterPath.isEmpty) continue;
      final name = '${chapter['name'] ?? chapter['title'] ?? ''}'.trim();
      out.add(NovelChapterLink(
        path: chapterPath,
        name: name.isEmpty ? 'Chapter' : name,
        chapterNumber: double.tryParse('${chapter['chapterNumber'] ?? ''}'),
      ));
    }
    return out;
  }

  /// One chapter's text, as HTML.
  Future<String> chapterText(NovelPluginEntry plugin, String path) async {
    final value = await _ask(plugin, 'parseChapter', [path]);
    return value is String ? value : '';
  }

  void dispose() => _http.close();
}

/// Ranks cross-source search results so exact matches beat substring noise
/// (port of the React app's `services/searchRelevance.ts`).
List<NovelBook> sortByRelevance(String query, List<NovelBook> items) {
  String normalize(String text) =>
      text.toLowerCase().replaceFirst(RegExp(r'^(the|a|an)\s+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  int score(String candidate) {
    final q = normalize(query);
    final t = normalize(candidate);
    if (q.isEmpty || t.isEmpty) return 0;
    var value = 0;
    if (t == q) {
      value += 10000;
    } else if (t.startsWith(q)) {
      value += 5000;
    } else if (t.contains(q)) {
      value += 3000;
    } else {
      final tokens = q.split(' ').where((token) => token.isNotEmpty).toList();
      if (tokens.isNotEmpty) {
        final hit = tokens.where(t.contains).length / tokens.length;
        value += (hit * 2000).round();
      }
    }
    if (value >= 5000) {
      final bonus = 500 - t.length;
      if (bonus > 0) value += bonus;
    }
    return value;
  }

  final indexed = [
    for (var i = 0; i < items.length; i += 1) (item: items[i], index: i, score: score(items[i].name)),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.index.compareTo(b.index);
    });
  return [for (final entry in indexed) entry.item];
}

/// A chapter's HTML split into readable blocks: headings, paragraphs and list
/// items, with scripts, styles and navigation chrome dropped.
class NovelBlock {
  final String text;
  final int level; // 0 = paragraph, 1..3 = heading
  const NovelBlock(this.text, {this.level = 0});
}

List<NovelBlock> novelHtmlToBlocks(String html) {
  final document = html_parser.parse(html);
  for (final junk in document.querySelectorAll('script, style, nav, header, footer, aside, form, button')) {
    junk.remove();
  }
  final blocks = <NovelBlock>[];
  final seen = <String>{};

  void add(String text, int level) {
    final clean = text.replaceAll(RegExp(r'[ \t\u00a0]+'), ' ').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    if (clean.isEmpty) return;
    final key = '$level:$clean';
    if (!seen.add(key)) return;
    blocks.add(NovelBlock(clean, level: level));
  }

  void walk(dom.Element element) {
    for (final child in element.children) {
      final tag = child.localName;
      if (const ['h1', 'h2', 'h3', 'h4'].contains(tag)) {
        final level = tag == 'h1' ? 1 : tag == 'h2' ? 2 : 3;
        add(child.text, level);
      } else if (tag == 'p' || tag == 'blockquote') {
        add(child.text, 0);
      } else if (tag == 'li') {
        add('• ${child.text.trim()}', 0);
      } else if (const ['div', 'section', 'article', 'main', 'body'].contains(tag)) {
        // A div whose own text is the whole paragraph (no block children).
        final hasBlockChildren = child.children.any((grand) =>
            const ['p', 'div', 'h1', 'h2', 'h3', 'h4', 'ul', 'ol', 'li', 'blockquote', 'section', 'article']
                .contains(grand.localName));
        if (!hasBlockChildren) {
          final text = child.text;
          if (text.contains('\n')) {
            for (final line in text.split(RegExp(r'\n+'))) {
              add(line, 0);
            }
          } else {
            add(text, 0);
          }
        } else {
          walk(child);
        }
      } else if (tag == 'br') {
        // Handled through the parent's text.
      } else {
        final hasBlockChildren = child.children.any((grand) =>
            const ['p', 'div', 'h1', 'h2', 'h3', 'h4', 'ul', 'ol', 'li', 'blockquote'].contains(grand.localName));
        if (hasBlockChildren) {
          walk(child);
        } else {
          add(child.text, 0);
        }
      }
    }
  }

  final body = document.body;
  if (body != null) {
    walk(body);
  } else {
    final text = document.documentElement?.text ?? '';
    for (final line in text.split(RegExp(r'\n+'))) {
      add(line, 0);
    }
  }
  if (blocks.isEmpty) {
    final text = document.body?.text ?? document.documentElement?.text ?? '';
    if (text.trim().isNotEmpty) blocks.add(NovelBlock(text.trim()));
  }
  return blocks;
}
