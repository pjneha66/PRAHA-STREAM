import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/models/addon.dart';
import 'package:praha_stream/services/debrid_service.dart';
import 'package:praha_stream/services/embed_providers.dart';
import 'package:praha_stream/services/jellyfin_service.dart';
import 'package:praha_stream/services/mdblist_service.dart';

void main() {
  test('embed presets build movie and series URLs', () {
    expect(embedPresets, hasLength(20));
    final provider = embedPresets.firstWhere((entry) => entry.id == 'vidlink');
    expect(
      buildEmbedUrl(provider, isSeries: false, tmdbId: '603'),
      'https://vidlink.pro/movie/603',
    );
    expect(
      buildEmbedUrl(provider, isSeries: true, tmdbId: '1399', season: 2, episode: 5),
      'https://vidlink.pro/tv/1399/2/5',
    );
    expect(
      () => buildEmbedUrl(provider, isSeries: false, tmdbId: ''),
      throwsA(isA<FormatException>()),
    );
    final idProvider = embedPresets.firstWhere((entry) => entry.id == 'vixsrc');
    expect(
      buildEmbedUrl(idProvider, isSeries: false, imdbId: 'tt0133093'),
      'https://vixsrc.to/movie/tt0133093',
    );
  });

  test('embed template validation rejects unsafe or malformed templates', () {
    expect(() => validateEmbedTemplate('http://x.example/movie/{tmdb}', 'movie'), throwsFormatException);
    expect(() => validateEmbedTemplate('https://x.example/movie/{season}', 'movie'), throwsFormatException);
    expect(() => validateEmbedTemplate('https://user:pw@x.example/movie/{tmdb}', 'movie'), throwsFormatException);
    expect(() => validateEmbedTemplate('https://x.example/tv/{tmdb}/{season}', 'series'), throwsFormatException);
    expect(() => validateEmbedTemplate('https://x.example/tv/{tmdb}/{season}/{episode}', 'series'), returnsNormally);
  });

  test('applyEmbedOverrides keeps presets on corrupt values', () {
    final overridden = applyEmbedOverrides(embedPresets, {
      'vidlink': {'movie': 'https://alt.example/movie/{tmdb}', 'series': 'https://alt.example/tv/{tmdb}/{season}/{episode}'},
      'videasy': {'movie': 'not-a-url', 'series': 'bad'},
    });
    expect(overridden.firstWhere((entry) => entry.id == 'vidlink').movie, 'https://alt.example/movie/{tmdb}');
    expect(overridden.firstWhere((entry) => entry.id == 'videasy').movie, embedPresets.firstWhere((entry) => entry.id == 'videasy').movie);
  });

  test('debrid helpers extract hashes, build magnets and pick the largest Premiumize file', () {
    expect(extractInfoHash(infoHash: 'ABCDEF0123456789abcdef0123456789abcdef01'), 'abcdef0123456789abcdef0123456789abcdef01');
    expect(extractInfoHash(url: 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'), '0123456789abcdef0123456789abcdef01234567');
    expect(isMagnetOrTorrent(url: 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'), isTrue);
    expect(isMagnetOrTorrent(url: 'https://cdn.example/file.mp4'), isFalse);
    final magnet = buildMagnetUri(infoHash: '0123456789abcdef0123456789abcdef01234567', title: 'Film');
    expect(magnet, 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Film');
    expect(debridLabel('realdebrid'), 'Real-Debrid');
    expect(debridLabel('none'), 'Debrid');
    expect(
      selectPremiumizeLink([
        {'path': '/small.mp4', 'size': 10, 'link': 'https://a/1'},
        {'path': '/big.mkv', 'size': 99, 'link': 'https://a/2'},
        {'path': '/subs.srt', 'size': 500, 'link': 'https://a/3'},
      ]),
      'https://a/2',
    );
  });

  test('DebridService resolves a Real-Debrid magnet into a direct URL and caches it', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path.endsWith('/torrents/addMagnet')) return http.Response('{"id":"t1"}', 200);
      if (request.url.path.endsWith('/torrents/info/t1')) {
        if (calls.where((call) => call.endsWith('/torrents/info/t1')).length == 1) {
          return http.Response(jsonEncode({
            'files': [
              {'id': 1, 'path': '/movie.mkv', 'bytes': 100},
              {'id': 2, 'path': '/sample.mp4', 'bytes': 10},
            ],
          }), 200);
        }
        return http.Response('{"status":"downloaded","links":["https://rd.example/link"]}', 200);
      }
      if (request.url.path.endsWith('/unrestrict/link')) return http.Response('{"download":"https://cdn.example/direct.mkv"}', 200);
      return http.Response('{}', 200);
    });
    final service = DebridService(httpClient: client);
    const stream = StreamSource(addonName: 'Knaben', addonId: 'knaben', title: 'Film', infoHash: '0123456789abcdef0123456789abcdef01234567', sourceType: 'scraper');
    final resolved = await service.resolveStream(stream, 'realdebrid', 'token');
    expect(resolved.url, 'https://cdn.example/direct.mkv');
    expect(resolved.addonName, contains('Real-Debrid'));
    expect(resolved.sourceType, 'debrid');
    final cached = await service.resolveStream(stream, 'realdebrid', 'token');
    expect(cached.url, 'https://cdn.example/direct.mkv');
    expect(calls.where((call) => call.endsWith('/torrents/addMagnet')), hasLength(1));
  });

  test('MDBList ratings parse, format and ignore invalid rows', () {
    final ratings = parseMdbListRatings({
      'keywords': [
        {'name': 'certified-fresh'}
      ],
      'ratings': [
        {'source': 'imdb', 'value': 8.4},
        {'source': 'tomatoes', 'value': 92},
        {'source': 'letterboxd', 'value': 3.2, 'score': 80},
        {'source': 'popcorn', 'value': 88},
        {'source': 'unknown', 'value': 5},
        {'source': 'trakt', 'value': 200},
      ],
    });
    expect(ratings.map((rating) => rating.source), ['imdb', 'tomatoes', 'letterboxd', 'audience']);
    expect(ratings.firstWhere((rating) => rating.source == 'tomatoes').certified, isTrue);
    expect(ratings.firstWhere((rating) => rating.source == 'letterboxd').value, 4);
    expect(formatMdbListRating(ratings.first), '8.4');
    expect(formatMdbListRating(ratings[1]), '92%');
  });

  test('Jellyfin normalizes the server URL and signs in, lists and builds streams', () async {
    expect(JellyfinService.normalizeJellyfinUrl(' https://jf.example/base/ '), 'https://jf.example/base');
    expect(() => JellyfinService.normalizeJellyfinUrl('ftp://x'), throwsA(isA<JellyfinException>()));
    expect(() => JellyfinService.normalizeJellyfinUrl('https://u:p@x'), throwsA(isA<JellyfinException>()));
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/Users/AuthenticateByName')) {
        expect(request.headers['X-Emby-Authorization'], contains('MediaBrowser Client="PRAHA STREAM"'));
        return http.Response(jsonEncode({'AccessToken': 'tok', 'User': {'Id': 'u1', 'Name': 'Neha'}}), 200);
      }
      if (request.url.path.endsWith('/Users/u1/Items')) {
        expect(request.headers['X-Emby-Token'], 'tok');
        return http.Response(jsonEncode({
          'Items': [
            {'Id': 'i1', 'Name': 'Film', 'Type': 'Movie', 'ProductionYear': 2020},
            {'Name': 'Bad'},
          ],
        }), 200);
      }
      if (request.url.path.endsWith('/Shows/s1/Episodes')) {
        return http.Response(jsonEncode([
          {'Id': 'e2', 'Name': 'Second', 'Type': 'Episode', 'ParentIndexNumber': 1, 'IndexNumber': 2},
          {'Id': 'e1', 'Name': 'First', 'Type': 'Episode', 'ParentIndexNumber': 1, 'IndexNumber': 1},
        ]), 200);
      }
      if (request.url.path.endsWith('/Sessions/Logout')) return http.Response('', 204);
      return http.Response('{}', 404);
    });
    final service = JellyfinService(httpClient: client);
    final session = await service.signIn('https://jf.example', 'neha', 'secret');
    expect(session.token, 'tok');
    expect(session.userId, 'u1');
    expect(session.name, 'Neha');
    final items = await service.listItems(session);
    expect(items.single.id, 'i1');
    expect(items.single.name, 'Film');
    final episodes = await service.listEpisodes(session, 's1');
    expect(episodes.map((episode) => episode.id), ['e1', 'e2']);
    expect(JellyfinService.streamUrl(session, 'i1'), contains('/Videos/i1/stream?static=true'));
    expect(JellyfinService.streamHeaders(session)['X-Emby-Token'], 'tok');
    await service.signOut(session);
  });
}
