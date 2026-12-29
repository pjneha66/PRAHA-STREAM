import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/manga_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _mangaJson(String id) => {
      'id': id,
      'attributes': {
        'title': {'en': 'Test Manga'},
        'altTitles': [
          {'ja': 'テスト'},
        ],
        'description': {'en': '<p>A short <b>summary</b>.</p>'},
        'year': 2020,
        'status': 'ongoing',
        'tags': [
          {
            'attributes': {
              'name': {'en': 'Action'},
            },
          },
        ],
      },
      'relationships': [
        {
          'type': 'cover_art',
          'attributes': {'fileName': 'cover file.jpg'},
        },
        {
          'type': 'author',
          'attributes': {'name': 'Manga Author'},
        },
      ],
    };

void main() {
  test('mapManga reads the title, cover, genres and strips html', () {
    final manga = MangaService.mapManga(_mangaJson('m1'))!;
    expect(manga.id, 'm1');
    expect(manga.title, 'Test Manga');
    expect(manga.summary, 'A short summary.');
    expect(manga.coverUrl, 'https://uploads.mangadex.org/covers/m1/cover%20file.jpg.256.jpg');
    expect(manga.year, '2020');
    expect(manga.genres, ['Action']);
    expect(manga.status, 'ongoing');
  });

  test('catalog sends the language and rating filters and maps results', () async {
    late Uri seen;
    final service = MangaService(httpClient: MockClient((request) async {
      seen = request.url;
      return _json({
        'data': [_mangaJson('m1')],
        'total': 1,
      });
    }));
    final items = await service.catalog(query: 'test', latest: true);
    expect(items.single.title, 'Test Manga');
    expect(seen.path, '/manga');
    expect(seen.queryParameters['title'], 'test');
    expect(seen.queryParametersAll['contentRating[]'], ['safe', 'suggestive']);
    expect(seen.queryParametersAll['availableTranslatedLanguage[]'], ['en']);
    expect(seen.queryParameters['includes[]'], 'cover_art');
  });

  test('catalog without a query orders by followed count or latest', () async {
    final urls = <Uri>[];
    final service = MangaService(httpClient: MockClient((request) async {
      urls.add(request.url);
      return _json({'data': <Object>[], 'total': 0});
    }));
    await service.catalog();
    await service.catalog(latest: true);
    expect(urls[0].queryParameters['order[followedCount]'], 'desc');
    expect(urls[1].queryParameters['order[latestUploadedChapter]'], 'desc');
  });

  test('detail reads the author and readable chapters only', () async {
    final service = MangaService(httpClient: MockClient((request) async {
      if (request.url.path == '/manga/m1') {
        expect(request.url.queryParametersAll['includes[]'], ['cover_art', 'author']);
        return _json({'data': _mangaJson('m1')});
      }
      if (request.url.path == '/manga/m1/feed') {
        return _json({
          'data': [
            {
              'id': 'c1',
              'attributes': {'chapter': '1', 'title': 'Start', 'pages': 20, 'translatedLanguage': 'en'},
            },
            {
              'id': 'c2',
              'attributes': {'chapter': '2', 'title': null, 'pages': 0, 'translatedLanguage': 'en'},
            },
            {
              'id': 'c3',
              'attributes': {'chapter': '3', 'title': 'Elsewhere', 'pages': 10, 'externalUrl': 'https://x.example'},
            },
            {
              'id': 'c4',
              'attributes': {'chapter': '4', 'title': null, 'pages': 5, 'translatedLanguage': 'en'},
            },
          ],
        });
      }
      return _json(<String, dynamic>{});
    }));
    final detail = await service.detail('m1');
    expect(detail.author, 'Manga Author');
    expect(detail.chapters.map((c) => c.id).toList(), ['c1', 'c4']);
    expect(detail.chapters[0].title, 'Chapter 1 · Start');
    expect(detail.chapters[1].title, 'Chapter 4');
  });

  test('pages builds https image urls and refuses a non-https server', () async {
    final service = MangaService(httpClient: MockClient((request) async {
      expect(request.url.path, '/at-home/server/c1');
      return _json({
        'baseUrl': 'https://uploads.example',
        'chapter': {
          'hash': 'hash1',
          'data': ['p1.png', 'p2.png'],
        },
      });
    }));
    final pages = await service.pages('c1');
    expect(pages, [
      'https://uploads.example/data/hash1/p1.png',
      'https://uploads.example/data/hash1/p2.png',
    ]);

    final bad = MangaService(httpClient: MockClient((_) async => _json({
          'baseUrl': 'http://insecure.example',
          'chapter': {
            'hash': 'h',
            'data': ['p1.png'],
          },
        })));
    await expectLater(() => bad.pages('c1'), throwsA(isA<MangaException>()));
  });

  test('a non-2xx answer becomes a MangaException', () async {
    final service = MangaService(httpClient: MockClient((_) async => _json({'error': 'nope'}, 503)));
    await expectLater(() => service.catalog(), throwsA(isA<MangaException>()));
  });
}
