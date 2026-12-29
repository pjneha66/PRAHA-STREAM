import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/anime_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _mediaJson({
  int id = 21,
  String name = 'ONE PIECE',
  int score = 88,
  String format = 'TV',
}) =>
    {
      'id': id,
      'idMal': id,
      'title': {'romaji': name, 'english': name, 'native': null},
      'coverImage': {
        'extraLarge': 'https://img.example/cover-xl.jpg',
        'large': 'https://img.example/cover-l.jpg',
      },
      'bannerImage': 'https://img.example/banner.jpg',
      'description': 'Pirate <i>adventures</i>.<br>Second line &amp; more.',
      'genres': ['Action', 'Adventure'],
      'averageScore': score,
      'episodes': 1100,
      'status': 'RELEASING',
      'format': format,
      'seasonYear': 1999,
    };

void main() {
  test('mapMedia reads titles, artwork, clean description and score', () {
    final anime = AnimeService.mapMedia(_mediaJson())!;
    expect(anime.id, 21);
    expect(anime.title, 'ONE PIECE');
    expect(anime.coverUrl, 'https://img.example/cover-xl.jpg');
    expect(anime.bannerUrl, 'https://img.example/banner.jpg');
    expect(anime.description, 'Pirate adventures.\nSecond line & more.');
    expect(anime.genres, ['Action', 'Adventure']);
    expect(anime.score, 88);
    expect(anime.rating, closeTo(8.8, 0.001));
    expect(anime.episodes, 1100);
    expect(anime.year, 1999);
    expect(anime.metaLabel, contains('1100 episodes'));
    expect(anime.isMovie, isFalse);
    expect(AnimeService.mapMedia({'id': null, 'title': {}}), isNull);
    expect(AnimeService.mapMedia({'id': 5, 'title': {'english': ''}}), isNull);
  });

  test('trending posts a GraphQL query with the TRENDING sort and parses the page', () async {
    final client = AnimeService(httpClient: MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.toString(), 'https://graphql.anilist.co');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['query'], contains('MediaSort'));
      expect(body['variables']['sort'], ['TRENDING_DESC']);
      expect(body['variables']['page'], 1);
      return _json({
        'data': {
          'Page': {
            'media': [_mediaJson()],
          },
        },
      });
    }));
    final items = await client.trending();
    expect(items.single.title, 'ONE PIECE');
  });

  test('search sends the search variable and skips empty queries', () async {
    var called = 0;
    final client = AnimeService(httpClient: MockClient((request) async {
      called++;
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['variables']['search'], 'frieren');
      return _json({
        'data': {
          'Page': {
            'media': [_mediaJson(id: 154587, name: 'Sousou no Frieren')],
          },
        },
      });
    }));
    final items = await client.search('  frieren  ');
    expect(items.single.id, 154587);
    expect(await client.search('   '), isEmpty);
    expect(called, 1);
  });

  test('detail reads Media and surfaces GraphQL errors', () async {
    final ok = AnimeService(httpClient: MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['variables']['id'], 7);
      return _json({'data': {'Media': _mediaJson(id: 7, name: 'Detail Show')}});
    }));
    final anime = await ok.detail(7);
    expect(anime?.title, 'Detail Show');

    final bad = AnimeService(httpClient: MockClient((_) async => _json({
          'errors': [
            {'message': 'Too many requests'},
          ],
        })));
    await expectLater(() => bad.detail(1), throwsA(isA<AnimeException>().having((e) => e.message, 'message', contains('Too many'))));

    final limited = AnimeService(httpClient: MockClient((_) async => _json({}, 429)));
    await expectLater(() => limited.trending(), throwsA(isA<AnimeException>().having((e) => e.message, 'message', contains('rate limit'))));
  });

  test('cinemetaIdFor prefers an exact name and matching year, falling back to movies', () async {
    final requested = <String>[];
    final client = AnimeService(httpClient: MockClient((request) async {
      requested.add(request.url.toString());
      if (request.url.path.contains('/series/')) {
        return _json({
          'metas': [
            {'id': 'tt999', 'name': 'One Piece Live', 'releaseInfo': '2099'},
            {'id': 'tt0388629', 'name': 'One Piece', 'releaseInfo': '1999–'},
          ],
        });
      }
      return _json({
        'metas': [
          {'id': 'tt3717532', 'name': 'Naruto the Movie', 'releaseInfo': '2014'},
        ],
      });
    }));
    final id = await client.cinemetaIdFor('One Piece', year: 1999);
    expect(id, 'tt0388629');
    expect(requested.first, contains('/catalog/series/top/search='));

    final movieId = await client.cinemetaIdFor('Naruto the Movie', year: 2014, preferMovie: true);
    expect(movieId, 'tt3717532');
    expect(requested.last, contains('/catalog/movie/top/search='));
  });

  test('cinemetaIdFor returns null when nothing matches confidently', () async {
    final client = AnimeService(httpClient: MockClient((_) async => _json({'metas': <Object>[]})));
    expect(await client.cinemetaIdFor('Unknown Anime'), isNull);
  });
}
