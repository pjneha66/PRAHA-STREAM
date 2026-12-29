import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/models/media_item.dart';
import 'package:praha_stream/services/tmdb_client.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  test('trending sends the v3 api_key and skips person results', () async {
    final client = TmdbClient('v3key', httpClient: MockClient((request) async {
      expect(request.url.host, 'api.themoviedb.org');
      expect(request.url.path, '/3/trending/all/week');
      expect(request.url.queryParameters['api_key'], 'v3key');
      expect(request.headers.containsKey('Authorization'), isFalse);
      return _json({
        'results': [
          {'media_type': 'movie', 'id': 1, 'title': 'Alpha', 'poster_path': '/a.jpg'},
          {'media_type': 'person', 'id': 9, 'name': 'Someone'},
          {'media_type': 'tv', 'id': 2, 'name': 'Beta', 'first_air_date': '2021-05-01'},
        ],
      });
    }));
    final items = await client.trending();
    expect(items.map((i) => i.title).toList(), ['Alpha', 'Beta']);
  });

  test('a v4 read token goes in the Authorization header', () async {
    final client = TmdbClient('eyJhbGciOiJIUzI1NiJ9.payload', httpClient: MockClient((request) async {
      expect(request.headers['Authorization'], startsWith('Bearer eyJ'));
      expect(request.url.queryParameters.containsKey('api_key'), isFalse);
      return _json({'results': <Object>[]});
    }));
    await client.popularMovies();
  });

  test('rejected keys surface a 401 TmdbException', () async {
    final client = TmdbClient('bad', httpClient: MockClient((_) async => _json({'status_message': 'Invalid API key'}, 401)));
    await expectLater(
      () => client.validate(),
      throwsA(isA<TmdbException>().having((e) => e.status, 'status', 401).having((e) => e.message, 'message', contains('401'))),
    );
  });

  test('discover forwards the genre filter', () async {
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      expect(request.url.path, '/3/discover/tv');
      expect(request.url.queryParameters['with_genres'], '18,35');
      return _json({
        'results': [
          {'id': 10, 'name': 'Drama Show', 'first_air_date': '2022-01-01'},
        ],
      });
    }));
    final items = await client.discover(type: MediaType.tv, genreIds: [18, 35]);
    expect(items.single.title, 'Drama Show');
  });

  test('details parses cast, similar titles, seasons and the trailer', () async {
    late Uri seen;
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      seen = request.url;
      return _json({
        'id': 100,
        'name': 'Show',
        'first_air_date': '2020-01-01',
        'external_ids': {'imdb_id': 'tt1234567'},
        'genres': [
          {'id': 18, 'name': 'Drama'},
        ],
        'number_of_seasons': 2,
        'credits': {
          'cast': [
            {'name': 'Lead Actor', 'character': 'Hero', 'profile_path': '/p.jpg'},
            {'name': ''},
          ],
        },
        'similar': {
          'results': [
            {'id': 100, 'name': 'Show'},
            {'id': 101, 'name': 'Similar One'},
          ],
        },
        'recommendations': {
          'results': [
            {'id': 101, 'name': 'Similar One'},
            {'id': 102, 'name': 'Similar Two'},
          ],
        },
        'seasons': [
          {'season_number': 2, 'name': 'Season 2', 'episode_count': 10},
          {'season_number': 0, 'name': 'Specials', 'episode_count': 3},
          {'season_number': 1, 'name': 'Season 1', 'episode_count': 8},
        ],
        'videos': {
          'results': [
            {'site': 'YouTube', 'type': 'Trailer', 'official': false, 'key': 'unofficial'},
            {'site': 'YouTube', 'type': 'Trailer', 'official': true, 'key': 'official'},
          ],
        },
      });
    }));
    final details = await client.details(const MediaItem(id: 100, type: MediaType.tv, title: 'Show', overview: ''));
    expect(seen.queryParameters['append_to_response'], contains('videos'));
    expect(details.item.imdbId, 'tt1234567');
    expect(details.cast.single.name, 'Lead Actor');
    expect(details.similar.map((s) => s.title).toList(), ['Similar One', 'Similar Two']);
    expect(details.seasons.map((s) => s.seasonNumber).toList(), [1, 2]);
    expect(details.trailerKey, 'official');
  });

  test('discoverPick asks for best-rated titles with the mood filters', () async {
    late Uri seen;
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      seen = request.url;
      return _json({
        'results': [
          {'id': 11, 'title': 'Pick Me', 'poster_path': '/p.jpg', 'vote_average': 8.1},
          {'id': 12, 'title': 'No Poster', 'vote_average': 7.9},
        ],
      });
    }));
    final picks = await client.discoverPick(type: MediaType.movie, maxRuntime: 90, genreId: 35);
    expect(seen.path, '/3/discover/movie');
    expect(seen.queryParameters['sort_by'], 'vote_average.desc');
    expect(seen.queryParameters['vote_count.gte'], '300');
    expect(seen.queryParameters['with_runtime.lte'], '90');
    expect(seen.queryParameters['with_genres'], '35');
    expect(picks.map((p) => p.title).toList(), ['Pick Me']);
  });

  test('discoverPick for series never sends a runtime filter', () async {
    late Uri seen;
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      seen = request.url;
      return _json({'results': <Object>[]});
    }));
    await client.discoverPick(type: MediaType.tv, maxRuntime: 45);
    expect(seen.path, '/3/discover/tv');
    expect(seen.queryParameters.containsKey('with_runtime.lte'), isFalse);
  });

  test('searchCollections parses TMDB collection results', () async {
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      expect(request.url.path, '/3/search/collection');
      expect(request.url.queryParameters['query'], 'harry potter');
      return _json({
        'results': [
          {'id': 10, 'name': 'Harry Potter Collection', 'poster_path': '/hp.jpg'},
          {'id': 11, 'name': ''},
        ],
      });
    }));
    final collections = await client.searchCollections('  harry potter ');
    expect(collections.single.id, 10);
    expect(collections.single.title, 'Harry Potter Collection');
    expect(collections.single.posterUrl, 'https://image.tmdb.org/t/p/w500/hp.jpg');
    expect(await client.searchCollections('  '), isEmpty);
  });

  test('collectionMovies sorts the parts by release date', () async {
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      expect(request.url.path, '/3/collection/10');
      return _json({
        'parts': [
          {'id': 2, 'title': 'Part Two', 'release_date': '2001-01-01'},
          {'id': 1, 'title': 'Part One', 'release_date': '1999-01-01', 'poster_path': '/p1.jpg'},
        ],
      });
    }));
    final items = await client.collectionMovies(10);
    expect(items.map((i) => i.title).toList(), ['Part One', 'Part Two']);
    expect(items.first.posterUrl, 'https://image.tmdb.org/t/p/w500/p1.jpg');
  });

  test('episodes are mapped with their real season number', () async {
    final client = TmdbClient('k', httpClient: MockClient((request) async {
      expect(request.url.path, '/3/tv/5/season/3');
      return _json({
        'episodes': [
          {'season_number': 3, 'episode_number': 1, 'name': 'Premiere', 'runtime': 45},
        ],
      });
    }));
    final episodes = await client.episodes(5, 3);
    expect(episodes.single.name, 'Premiere');
    expect(episodes.single.code, 'S03 · E01');
  });
}
