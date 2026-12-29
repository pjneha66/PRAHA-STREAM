import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/novel_service.dart';
import 'package:praha_stream/services/nuvio_service.dart';

void main() {
  test('parsePluginList accepts a bare array and a wrapped list, resolving script URLs', () {
    final parsed = NovelService.parsePluginList([
      {'id': 'a', 'name': 'Alpha', 'url': 'plugins/a.js', 'site': 'https://a.example', 'lang': 'en'},
      {'id': 'b', 'name': 'Broken'},
    ]);
    expect(parsed, hasLength(1));
    expect(parsed.first.name, 'Alpha');
    expect(NovelService.resolvePluginUrl('https://repo.example/plugins.json', 'plugins/a.js'), 'https://repo.example/plugins/a.js');
    final wrapped = NovelService.parsePluginList({
      'plugins': [
        {'id': 'c', 'name': 'Gamma', 'url': 'https://x.example/c.js'},
      ],
    });
    expect(wrapped.single.id, 'c');
  });

  test('novelBook resolves a relative cover against the site', () {
    final book = NovelService.novelBook(
      {'path': '/book/1', 'title': 'A Title', 'image': '/covers/1.jpg'},
      'https://site.example',
    );
    expect(book?.name, 'A Title');
    expect(book?.cover, 'https://site.example/covers/1.jpg');
    expect(NovelService.novelBook({'path': ''}, 'https://site.example'), isNull);
  });

  test('sortByRelevance puts exact titles first and keeps order on ties', () {
    const books = [
      NovelBook(path: '1', name: 'The Other Story'),
      NovelBook(path: '2', name: 'Shadow'),
      NovelBook(path: '3', name: 'Shadow Slave'),
    ];
    final sorted = sortByRelevance('Shadow', books);
    expect(sorted.first.name, 'Shadow');
    expect(sorted[1].name, 'Shadow Slave');
  });

  test('novelHtmlToBlocks keeps paragraphs and headings, dropping scripts', () {
    final blocks = novelHtmlToBlocks('''
<div class="chapter">
  <h2>Chapter 1</h2>
  <p>First paragraph.</p>
  <p>Second <b>paragraph</b>.</p>
  <script>var x = 1;</script>
</div>
''');
    expect(blocks.map((block) => block.text).toList(), containsAll(['Chapter 1', 'First paragraph.', 'Second paragraph.']));
    expect(blocks.first.level, 2);
    expect(blocks.any((block) => block.text.contains('var x')), isFalse);
  });

  test('Nuvio normalizes repository URLs', () {
    expect(NuvioService.normalizeRepositoryUrl('example.com/repo'), 'https://example.com/repo/manifest.json');
    expect(NuvioService.normalizeRepositoryUrl('https://example.com/repo/manifest.json'), 'https://example.com/repo/manifest.json');
    expect(() => NuvioService.normalizeRepositoryUrl('  '), throwsA(isA<NuvioException>()));
  });

  test('Nuvio results map to stream sources with quality text and torrent handling', () {
    const scraper = NuvioScraper(
      id: 'repo:one',
      name: 'One',
      version: '1.0.0',
      filename: 'one.js',
      repositoryUrl: 'https://repo.example/manifest.json',
      code: '',
    );
    final streams = NuvioService.normalizeResults([
      {'title': '1080p stream', 'url': 'https://cdn.example/video.m3u8', 'quality': '1080p', 'size': '1.2 GB', 'language': 'en', 'seeders': 12, 'referer': 'https://site.example/'},
      {'title': 'Torrent only', 'infoHash': 'abc', 'quality': '720p'},
      {'title': 'No url'},
    ], scraper, 'My Repo');
    expect(streams, hasLength(2));
    expect(streams.first.url, 'https://cdn.example/video.m3u8');
    expect(streams.first.description, contains('1080p'));
    expect(streams.first.description, contains('seeders 12'));
    expect(streams.first.headers['Referer'], 'https://site.example/');
    expect(streams.first.addonName, 'My Repo');
    expect(streams.last.url, isNull);
    expect(streams.last.infoHash, 'abc');
    expect(streams.last.playable, isFalse);
  });
}
