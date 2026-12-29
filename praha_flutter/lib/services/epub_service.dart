import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

class EpubException implements Exception {
  final String message;
  const EpubException(this.message);
  @override
  String toString() => message;
}

class LocalEpubChapter {
  final String label;
  final String href;

  const LocalEpubChapter({required this.label, required this.href});

  Map<String, dynamic> toJson() => {'label': label, 'href': href};

  static LocalEpubChapter? tryFromJson(Map<String, dynamic> json) {
    final href = (json['href'] ?? '').toString();
    if (href.isEmpty) return null;
    return LocalEpubChapter(label: (json['label'] ?? 'Chapter').toString(), href: href);
  }
}

class LocalEpubBook {
  final String id;
  final String title;
  final String? author;
  final String? description;
  final List<LocalEpubChapter> chapters;
  final int addedAt;

  const LocalEpubBook({
    required this.id,
    required this.title,
    this.author,
    this.description,
    this.chapters = const [],
    this.addedAt = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'description': description,
        'chapters': chapters.map((chapter) => chapter.toJson()).toList(),
        'addedAt': addedAt,
      };

  static LocalEpubBook? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final title = (json['title'] ?? '').toString();
    if (id.isEmpty || title.isEmpty) return null;
    final chapters = <LocalEpubChapter>[];
    if (json['chapters'] is List) {
      for (final entry in json['chapters'] as List) {
        if (entry is Map) {
          final chapter = LocalEpubChapter.tryFromJson(Map<String, dynamic>.from(entry));
          if (chapter != null) chapters.add(chapter);
        }
      }
    }
    return LocalEpubBook(
      id: id,
      title: title,
      author: json['author'] as String?,
      description: json['description'] as String?,
      chapters: chapters,
      addedAt: (json['addedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Port of services/localEpub.ts: keeps `.epub` files on the device and reads
/// their metadata, spine and chapter text with `package:archive` + `package:html`
/// instead of epubjs.
class EpubService {
  EpubService({Directory? directory}) : _directoryOverride = directory;

  final Directory? _directoryOverride;

  Future<Directory> _dir() async {
    final base = _directoryOverride ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/epubs');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<List<LocalEpubBook>> listBooks() async {
    final dir = await _dir();
    final indexFile = File('${dir.path}/index.json');
    if (!indexFile.existsSync()) return const [];
    try {
      final decoded = jsonDecode(await indexFile.readAsString());
      if (decoded is! List) return const [];
      final books = <LocalEpubBook>[];
      for (final entry in decoded) {
        if (entry is Map) {
          final book = LocalEpubBook.tryFromJson(Map<String, dynamic>.from(entry));
          if (book != null && File('${dir.path}/${book.id}.epub').existsSync()) books.add(book);
        }
      }
      books.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return books;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveIndex(List<LocalEpubBook> books) async {
    final dir = await _dir();
    await File('${dir.path}/index.json').writeAsString(jsonEncode(books.map((book) => book.toJson()).toList()));
  }

  Future<LocalEpubBook> importFile(File file) async {
    final bytes = await file.readAsBytes();
    final name = file.uri.pathSegments.isEmpty ? 'book.epub' : file.uri.pathSegments.last;
    return importBytes(bytes, fallbackName: name);
  }

  Future<LocalEpubBook> importBytes(Uint8List bytes, {String fallbackName = 'book.epub'}) async {
    final parsed = parseEpub(bytes, fallbackName: fallbackName);
    final id = 'local:${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final dir = await _dir();
    await File('${dir.path}/$id.epub').writeAsBytes(bytes, flush: true);
    final book = LocalEpubBook(
      id: id,
      title: parsed.title,
      author: parsed.author,
      description: parsed.description,
      chapters: parsed.chapters,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final books = (await listBooks()).toList()..insert(0, book);
    await _saveIndex(books);
    return book;
  }

  Future<void> removeBook(String id) async {
    final dir = await _dir();
    final file = File('${dir.path}/$id.epub');
    if (file.existsSync()) file.deleteSync();
    final books = (await listBooks()).where((book) => book.id != id).toList();
    await _saveIndex(books);
  }

  Future<List<String>> chapterParagraphs(LocalEpubBook book, int chapterIndex) async {
    if (chapterIndex < 0 || chapterIndex >= book.chapters.length) {
      throw const EpubException('This chapter is missing from the file.');
    }
    final dir = await _dir();
    final file = File('${dir.path}/${book.id}.epub');
    if (!file.existsSync()) throw const EpubException('This book is no longer on this device.');
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final opfPath = _findOpfPath(archive);
    final baseDir = _dirOf(opfPath);
    final chapter = book.chapters[chapterIndex];
    final entryPath = _resolve(baseDir, chapter.href);
    final entry = archive.findFile(entryPath) ?? archive.findFile(chapter.href);
    if (entry == null) throw const EpubException('This chapter is missing from the file.');
    final html = utf8.decode(entry.content, allowMalformed: true);
    final paragraphs = htmlToParagraphs(html);
    if (paragraphs.isEmpty) throw const EpubException('This chapter has no readable text.');
    return paragraphs;
  }

  /// Parses the container, OPF metadata and spine of an EPUB without keeping it.
  static ({String title, String? author, String? description, List<LocalEpubChapter> chapters}) parseEpub(
    Uint8List bytes, {
    String fallbackName = 'book.epub',
  }) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (_) {
      throw const EpubException('That file is not a readable EPUB.');
    }
    final opfPath = _findOpfPath(archive);
    final opfEntry = archive.findFile(opfPath);
    if (opfEntry == null) throw const EpubException('That EPUB is missing its package file.');
    final opf = utf8.decode(opfEntry.content, allowMalformed: true);
    final XmlDocument opfDoc;
    try {
      opfDoc = XmlDocument.parse(opf);
    } catch (_) {
      throw const EpubException('That EPUB’s package file is unreadable.');
    }
    final baseDir = _dirOf(opfPath);
    Iterable<XmlElement> elementsNamed(String name) =>
        opfDoc.descendants.whereType<XmlElement>().where((element) => element.name.local == name);

    String meta(String name) {
      final matches = elementsNamed(name);
      return matches.isEmpty ? '' : (matches.first.innerText.trim());
    }

    final title = meta('title').isNotEmpty ? meta('title') : fallbackName.replaceFirst(RegExp(r'\.epub$', caseSensitive: false), '');
    if (title.isEmpty) throw const EpubException('That file has no title.');
    final author = meta('creator').isEmpty ? null : meta('creator');
    final descRaw = meta('description');
    final description = descRaw.isEmpty ? null : html_parser.parseFragment(descRaw).text?.trim();

    final manifest = <String, ({String href, String mediaType, String properties})>{};
    final manifestElement = elementsNamed('manifest').isEmpty ? null : elementsNamed('manifest').first;
    for (final item in manifestElement?.childElements.where((element) => element.name.local == 'item') ?? const <XmlElement>[]) {
      final id = item.getAttribute('id') ?? '';
      final href = item.getAttribute('href') ?? '';
      if (id.isEmpty || href.isEmpty) continue;
      manifest[id] = (href: href, mediaType: item.getAttribute('media-type') ?? '', properties: item.getAttribute('properties') ?? '');
    }

    // Table of contents labels: EPUB3 nav first, then EPUB2 NCX.
    final labels = <String, String>{};
    final navItem = manifest.values.where((entry) => entry.properties.split(' ').contains('nav')).firstOrNull;
    if (navItem != null) {
      final navEntry = archive.findFile(_resolve(baseDir, navItem.href));
      if (navEntry != null) {
        final navDoc = html_parser.parse(utf8.decode(navEntry.content, allowMalformed: true));
        for (final link in navDoc.querySelectorAll('nav a[href]')) {
          final href = (link.attributes['href'] ?? '').split('#').first;
          final text = link.text.trim();
          if (href.isNotEmpty && text.isNotEmpty) labels.putIfAbsent(href, () => text);
        }
      }
    }
    final ncxItem = manifest.values.where((entry) => entry.mediaType == 'application/x-dtbncx+xml').firstOrNull;
    if (ncxItem != null) {
      final ncxEntry = archive.findFile(_resolve(baseDir, ncxItem.href));
      if (ncxEntry != null) {
        final ncx = utf8.decode(ncxEntry.content, allowMalformed: true);
        final labelMatches = RegExp(r'<text[^>]*>([\s\S]*?)</text>', caseSensitive: false).allMatches(ncx).toList();
        final srcMatches = RegExp(r'<content[^>]*src="([^"]+)"', caseSensitive: false).allMatches(ncx).toList();
        for (var i = 0; i < srcMatches.length && i < labelMatches.length; i++) {
          final href = srcMatches[i].group(1)!.split('#').first;
          final text = html_parser.parseFragment(labelMatches[i].group(1)!).text?.trim() ?? '';
          if (href.isNotEmpty && text.isNotEmpty) labels.putIfAbsent(href, () => text);
        }
      }
    }

    final chapters = <LocalEpubChapter>[];
    final spineElement = elementsNamed('spine').isEmpty ? null : elementsNamed('spine').first;
    for (final ref in spineElement?.childElements.where((element) => element.name.local == 'itemref') ?? const <XmlElement>[]) {
      final idref = ref.getAttribute('idref') ?? '';
      final item = manifest[idref];
      if (item == null) continue;
      if (item.mediaType.isNotEmpty && !item.mediaType.contains('html')) continue;
      final href = item.href;
      final label = labels[href] ?? 'Chapter ${chapters.length + 1}';
      chapters.add(LocalEpubChapter(label: label, href: _resolve(baseDir, href)));
    }
    if (chapters.isEmpty) throw const EpubException('That file has no chapters.');
    return (title: title, author: author, description: description, chapters: chapters);
  }

  static String _findOpfPath(Archive archive) {
    final container = archive.findFile('META-INF/container.xml');
    if (container != null) {
      final xml = utf8.decode(container.content, allowMalformed: true);
      final match = RegExp(r'full-path="([^"]+)"', caseSensitive: false).firstMatch(xml);
      if (match != null) return match.group(1)!;
    }
    final fallback = archive.files.where((file) => file.name.toLowerCase().endsWith('.opf')).toList();
    if (fallback.isEmpty) throw const EpubException('That EPUB is missing its package file.');
    return fallback.first.name;
  }

  static String _dirOf(String path) {
    final index = path.lastIndexOf('/');
    return index < 0 ? '' : path.substring(0, index + 1);
  }

  static String _resolve(String baseDir, String href) {
    final parts = <String>[];
    for (final segment in '$baseDir$href'.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(segment);
      }
    }
    final decoded = Uri.decodeFull(parts.join('/'));
    return decoded;
  }

  /// Converts chapter XHTML into readable paragraphs.
  static List<String> htmlToParagraphs(String html) {
    final doc = html_parser.parse(html);
    final body = doc.body;
    if (body == null) return const [];
    final out = <String>[];
    for (final element in body.querySelectorAll('p, h1, h2, h3, h4, h5, h6, blockquote, li, pre')) {
      final text = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) out.add(text);
    }
    if (out.isEmpty) {
      final text = body.text.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
      if (text.isNotEmpty) {
        out.addAll(text.split(RegExp(r'\n\s*\n')).map((block) => block.trim()).where((block) => block.isNotEmpty));
      }
    }
    return out;
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
