import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/comics_service.dart';

void main() {
  test('extractPageImages keeps the largest same-directory group and drops chrome', () {
    final html = '''
<html><body>
<img src="https://cdn.example/site/logo.png">
<img data-src="https://cdn.example/chapters/1/01.jpg">
<img data-lazy-src="https://cdn.example/chapters/1/02.webp">
<img src="https://cdn.example/chapters/1/03.jpg">
<img src="https://cdn.example/other/cover.jpg">
<img src="https://cdn.example/chapters/1/icon.png">
<script>window.__DATA__="https://cdn.example/chapters/1/04.jpg"</script>
</body></html>
''';
    final pages = extractPageImages(html, 'https://site.example/series/1/chapter/1');
    expect(pages, contains('https://cdn.example/chapters/1/01.jpg'));
    expect(pages, contains('https://cdn.example/chapters/1/02.webp'));
    expect(pages, contains('https://cdn.example/chapters/1/03.jpg'));
    expect(pages, contains('https://cdn.example/chapters/1/04.jpg'));
    expect(pages.any((url) => url.contains('logo')), isFalse);
    expect(pages.any((url) => url.contains('icon')), isFalse);
    expect(pages.any((url) => url.contains('/other/')), isFalse);
    expect(pages, hasLength(4));
  });

  test('search sends the source with spaces, parses NDJSON and dedupes titles', () async {
    late Map<String, dynamic> sent;
    final client = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        [
          jsonEncode({
            'source': 'vortex scans',
            'results': [
              {'id': 1, 'title': 'Alpha', 'url': 'https://agg.example/a/1', 'coverImage': 'https://img.example/1.jpg', 'latestChapter': 12},
              {'id': 2, 'title': 'alpha', 'url': 'https://agg.example/a/2'},
            ],
          }),
          jsonEncode({
            'source': 'webtoon',
            'results': [
              {'id': 3, 'title': 'Beta', 'url': 'https://agg.example/b/3'},
              {'id': 4, 'title': 'Broken'},
            ],
          }),
        ].join('\n'),
        200,
      );
    });
    final service = ComicsService(httpClient: client);
    final results = await service.search('alpha', subSource: 'vortex-scans');
    expect(sent['query'], 'alpha');
    expect(sent['source'], 'vortex scans');
    expect(results.map((r) => r.title).toList(), ['Alpha', 'Beta']);
    expect(results.first.cover, 'https://img.example/1.jpg');
    expect(results.first.latestChapter, 12);
    expect(results.first.id, 'vortex scans|1');
  });

  test('chapters parses the API answer and names a numbered chapter', () async {
    final client = MockClient((request) async => http.Response(
          jsonEncode({
            'chapters': [
              {'url': 'https://agg.example/c/1', 'number': 1, 'title': ''},
              {'url': 'https://agg.example/c/2', 'number': 2.5, 'title': 'Bonus'},
              {'url': 'not a url'},
            ],
          }),
          200,
        ));
    final service = ComicsService(httpClient: client);
    final chapters = await service.chapters('https://agg.example/s/1');
    expect(chapters, hasLength(2));
    expect(chapters.first.title, 'Chapter 1');
    expect(chapters.last.title, 'Bonus');
  });
}
