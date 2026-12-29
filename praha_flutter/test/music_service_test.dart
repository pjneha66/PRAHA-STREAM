import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/services/music_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _trackJson({String id = 'JNXQ74Z', String title = 'Club Sounds'}) => {
      'id': id,
      'title': title,
      'duration': 245,
      'genre': 'Electronic',
      'is_streamable': true,
      'user': {'name': 'Fer Bronckers', 'handle': 'FerBronckers'},
      'artwork': {
        '150x150': 'https://img.example/150.jpg',
        '480x480': 'https://img.example/480.jpg',
      },
    };

void main() {
  test('mapTrack reads the id, artist, artwork, duration and stream url', () {
    final track = MusicService.mapTrack(_trackJson())!;
    expect(track.id, 'JNXQ74Z');
    expect(track.title, 'Club Sounds');
    expect(track.artist, 'Fer Bronckers');
    expect(track.artworkUrl, 'https://img.example/480.jpg');
    expect(track.durationSeconds, 245);
    expect(track.durationLabel, '4:05');
    expect(track.streamUrl, 'https://api.audius.co/v1/tracks/JNXQ74Z/stream?app_name=PRAHA');
    expect(track.genre, 'Electronic');
  });

  test('mapTrack skips missing ids, titles and unstreamable tracks', () {
    expect(MusicService.mapTrack({'id': '', 'title': 'x'}), isNull);
    expect(MusicService.mapTrack({'id': 'a', 'title': ''}), isNull);
    expect(MusicService.mapTrack({..._trackJson(), 'is_streamable': false}), isNull);
  });

  test('trending sends the genre filter only when one is chosen', () async {
    final urls = <Uri>[];
    final service = MusicService(httpClient: MockClient((request) async {
      urls.add(request.url);
      return _json({
        'data': [_trackJson()],
      });
    }));
    final all = await service.trending();
    expect(all.single.title, 'Club Sounds');
    expect(urls[0].path, '/v1/tracks/trending');
    expect(urls[0].queryParameters['app_name'], 'PRAHA');
    expect(urls[0].queryParameters['limit'], '30');
    expect(urls[0].queryParameters.containsKey('genre'), isFalse);

    await service.trending(genre: 'Lo-Fi');
    expect(urls[1].queryParameters['genre'], 'Lo-Fi');
  });

  test('search sends the query and skips empty text', () async {
    var calls = 0;
    final service = MusicService(httpClient: MockClient((request) async {
      calls++;
      expect(request.url.path, '/v1/tracks/search');
      expect(request.url.queryParameters['query'], 'lofi');
      expect(request.url.queryParameters['app_name'], 'PRAHA');
      return _json({
        'data': [_trackJson(id: 'abc', title: 'Lofi Beats')],
      });
    }));
    final tracks = await service.search('  lofi ');
    expect(tracks.single.title, 'Lofi Beats');
    expect(await service.search('   '), isEmpty);
    expect(calls, 1);
  });

  test('a failing Audius answer becomes a MusicException', () async {
    final service = MusicService(httpClient: MockClient((_) async => _json({'error': 'down'}, 503)));
    await expectLater(() => service.trending(), throwsA(isA<MusicException>()));
  });
}
