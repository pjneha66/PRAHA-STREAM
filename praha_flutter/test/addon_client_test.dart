import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/models/addon.dart';
import 'package:praha_stream/services/addon_client.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Addon _addon({List<String> resources = const ['stream'], String base = 'https://addon.example'}) => Addon(
      manifestUrl: '$base/manifest.json',
      baseUrl: base,
      id: 'test',
      name: 'Test',
      version: '1.0.0',
      description: '',
      types: const ['movie'],
      resources: resources,
      catalogs: const [],
    );

void main() {
  group('normalizeManifestUrl', () {
    test('adds the scheme and the manifest path', () {
      expect(AddonClient.normalizeManifestUrl('v3-cinemeta.strem.io'), 'https://v3-cinemeta.strem.io/manifest.json');
      expect(AddonClient.normalizeManifestUrl('  https://addon.example/  '), 'https://addon.example/manifest.json');
      expect(AddonClient.normalizeManifestUrl('stremio://addon.example/manifest.json'), 'https://addon.example/manifest.json');
      expect(AddonClient.normalizeManifestUrl('https://addon.example/custom.json'), 'https://addon.example/custom.json');
    });

    test('rejects empty and malformed input', () {
      expect(() => AddonClient.normalizeManifestUrl('  '), throwsA(isA<AddonException>()));
      expect(() => AddonClient.normalizeManifestUrl('http://'), throwsA(isA<AddonException>()));
    });
  });

  test('fetchManifest reads the fields the app needs', () async {
    final client = AddonClient(httpClient: MockClient((request) async {
      expect(request.url.toString(), 'https://addon.example/manifest.json');
      return _json({
        'id': 'org.example.addon',
        'name': 'Example',
        'version': '2.1.0',
        'description': 'Streams',
        'types': ['movie', 'series'],
        'resources': ['catalog', 'stream', {'name': 'subtitles', 'types': ['movie']}],
        'catalogs': [
          {'type': 'movie', 'id': 'top', 'name': 'Top movies'},
        ],
        'logo': 'https://addon.example/logo.png',
      });
    }));
    final addon = await client.fetchManifest('addon.example');
    expect(addon.id, 'org.example.addon');
    expect(addon.name, 'Example');
    expect(addon.supportsStreams, isTrue);
    expect(addon.resources, containsAll(['catalog', 'stream', 'subtitles']));
    expect(addon.catalogs, ['movie · Top movies']);
    expect(addon.logo, 'https://addon.example/logo.png');
  });

  test('fetchManifest refuses a JSON that is not an addon manifest', () async {
    final client = AddonClient(httpClient: MockClient((_) async => _json({'hello': 'world'})));
    await expectLater(() => client.fetchManifest('https://addon.example'), throwsA(isA<AddonException>()));
  });

  test('fetchStreams parses urls, hashes and behaviorHints headers', () async {
    final client = AddonClient(httpClient: MockClient((request) async {
      expect(request.url.path, '/stream/series/tt0944947%3A1%3A2.json');
      return _json({
        'streams': [
          {'name': 'Torrentio', 'title': '1080p WEB-DL 👤 80', 'url': 'https://cdn.example/stream.m3u8'},
          {'name': 'Torrent', 'infoHash': 'abc123'},
          {'name': 'With headers', 'url': 'https://cdn.example/hls.m3u8', 'behaviorHints': {'headers': {'Referer': 'https://site.example'}}},
          {'name': 'No link'},
        ],
      });
    }));
    final streams = await client.fetchStreams(_addon(), type: 'series', id: 'tt0944947:1:2');
    expect(streams, hasLength(3));
    expect(streams[0].playable, isTrue);
    expect(streams[0].displayTitle, '1080p WEB-DL 👤 80');
    expect(streams[1].playable, isFalse);
    expect(streams[1].infoHash, 'abc123');
    expect(streams[2].headers['Referer'], 'https://site.example');
  });

  test('an addon without the stream resource is not asked at all', () async {
    var called = false;
    final client = AddonClient(httpClient: MockClient((_) async {
      called = true;
      return _json({'streams': <Object>[]});
    }));
    final streams = await client.fetchStreams(_addon(resources: ['catalog']), type: 'movie', id: 'tt1');
    expect(streams, isEmpty);
    expect(called, isFalse);
  });
}
