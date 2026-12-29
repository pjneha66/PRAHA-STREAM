import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/radio_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  group('parsers', () {
    test('SomaFM channels json becomes stations, loudest first', () {
      final body = jsonEncode({
        'channels': [
          {
            'id': 'groovesalad',
            'title': 'Groove Salad',
            'description': 'A nicely chilled plate of ambient beats.',
            'genre': 'ambient|chill',
            'listeners': 1200,
            'lastPlaying': 'Artist - Track',
            'image': 'https://somafm.com/img3/groovesalad-400.jpg',
            'playlists': [
              {'url': 'https://ice.somafm.com/groovesalad-64-aac', 'format': 'aac', 'quality': 'high'},
              {'url': 'https://ice.somafm.com/groovesalad-128-mp3', 'format': 'mp3', 'quality': 'high'},
              {'url': 'http://ice.somafm.com/groovesalad-128-mp3', 'format': 'mp3', 'quality': 'highest'},
            ],
          },
          {
            'id': 'lush',
            'title': 'Lush',
            'genre': 'chill',
            'listeners': 5000,
            'playlists': <Object>[],
          },
          {'id': '', 'title': 'No id'},
        ],
      });
      final stations = parseSomafmJson(body);
      expect(stations, hasLength(2));
      expect(stations.first.id, 'somafm:lush'); // highest listener count first
      expect(stations.last.name, 'SomaFM: Groove Salad');
      expect(stations.last.streamUrl, 'https://ice1.somafm.com/groovesalad-128-mp3');
      expect(stations.last.playlistUrl, 'https://ice.somafm.com/groovesalad-128-mp3');
      expect(stations.last.genre, 'ambient · chill');
      expect(stations.last.tags, ['ambient', 'chill']);
      expect(stations.last.source, 'somafm');
      expect(stations.last.logoUrl, 'https://somafm.com/img3/groovesalad-400.jpg');
    });

    test('Radio Browser json keeps working stations, drops broken and duplicate streams', () {
      final body = jsonEncode([
        {
          'stationuuid': 'abc',
          'name': 'Jazz FM',
          'url': 'http://old.example/jazz',
          'url_resolved': 'https://stream.example/jazz',
          'favicon': 'https://cdn.example/jazz.png',
          'tags': 'jazz, smooth',
          'country': 'United Kingdom',
          'countrycode': 'GB',
          'codec': 'MP3',
          'bitrate': 128,
          'votes': 42,
          'lastcheckok': 1,
        },
        {
          'stationuuid': 'broken',
          'name': 'Dead Radio',
          'url_resolved': 'https://stream.example/dead',
          'lastcheckok': 0,
        },
        {
          'stationuuid': 'dup',
          'name': 'Jazz mirror',
          'url_resolved': 'https://stream.example/jazz',
          'lastcheckok': 1,
        },
      ]);
      final stations = parseRadioBrowserJson(body);
      expect(stations, hasLength(1));
      final station = stations.single;
      expect(station.id, 'rb:abc');
      expect(station.name, 'Jazz FM');
      expect(station.streamUrl, 'https://stream.example/jazz');
      expect(station.logoUrl, 'https://cdn.example/jazz.png');
      expect(station.genre, 'jazz · smooth');
      expect(station.bitrate, 128);
      expect(station.source, 'radiobrowser');
    });

    test('playlist parsing reads pls by index and m3u lines, preferring https', () {
      expect(isPlaylistUrl('https://a.example/list.pls?x=1'), isTrue);
      expect(isPlaylistUrl('https://a.example/stream.m3u8'), isFalse);
      final pls = parsePlaylistUrls('file2=http://b.example/2\nfile1=https://a.example/1\n');
      expect(pls, ['https://a.example/1', 'http://b.example/2']);
      final m3u = parsePlaylistUrls('#EXTM3U\nhttp://b.example/1\nhttps://a.example/2\n');
      expect(m3u, ['http://b.example/1', 'https://a.example/2']);
      expect(pickBestStreamUrl(m3u), 'https://a.example/2');
      expect(pickBestStreamUrl(['http://only.example/1']), 'http://only.example/1');
    });
  });

  group('RadioService', () {
    test('falls back to the next Radio Browser mirror', () async {
      var calls = 0;
      final client = RadioService(httpClient: MockClient((request) async {
        calls++;
        if (request.url.host == radioBrowserHosts.first) return _json({'error': 'down'}, 503);
        return _json([
          {'stationuuid': 'x', 'name': 'Mirror FM', 'url_resolved': 'https://mirror.example/stream', 'lastcheckok': 1},
        ]);
      }));
      final stations = await client.browse('top');
      expect(calls, 2);
      expect(stations.single.name, 'Mirror FM');
    });

    test('jazz category leads with the SomaFM jazz channels before Radio Browser', () async {
      final client = RadioService(httpClient: MockClient((request) async {
        if (request.url.toString() == somafmChannelsUrl) {
          return _json({
            'channels': [
              {'id': 'secretagent', 'title': 'Secret Agent', 'listeners': 10, 'playlists': <Object>[]},
              {'id': 'other', 'title': 'Other', 'listeners': 900, 'playlists': <Object>[]},
            ],
          });
        }
        return _json([
          {'stationuuid': 'rb', 'name': 'Jazz Radio', 'url_resolved': 'https://jazz.example/stream', 'lastcheckok': 1},
        ]);
      }));
      final stations = await client.browse('jazz');
      expect(stations.first.id, 'somafm:secretagent');
      expect(stations.map((s) => s.name), contains('Jazz Radio'));
      expect(stations.map((s) => s.name), isNot(contains('SomaFM: Other')));
    });

    test('resolvePlayableUrl follows a .pls playlist to its https stream', () async {
      final service = RadioService(httpClient: MockClient((request) async {
        expect(request.url.toString(), 'https://playlist.example/station.pls');
        return http.Response('file1=http://plain.example/s\nfile2=https://secure.example/s\n', 200);
      }));
      const station = RadioStation(
        id: 'rb:pls',
        name: 'PLS Station',
        streamUrl: 'https://playlist.example/station.pls',
        playlistUrl: 'https://playlist.example/station.pls',
      );
      final url = await service.resolvePlayableUrl(station);
      expect(url, 'https://secure.example/s');
    });
  });
}
