import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:praha_stream/models/addon.dart';
import 'package:praha_stream/models/media_item.dart';
import 'package:praha_stream/services/addon_client.dart';
import 'package:praha_stream/services/shorts_service.dart';

http.Response _json(Object payload, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(payload)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Addon _addon({
  String url = 'https://addon.example',
  bool enabled = true,
  List<String> resources = const ['catalog', 'stream'],
  List<AddonCatalog> defs = const [],
}) =>
    Addon(
      manifestUrl: '$url/manifest.json',
      baseUrl: url,
      id: 'test',
      name: 'Test Addon',
      version: '1.0.0',
      description: '',
      types: const ['movie'],
      resources: resources,
      catalogs: const [],
      catalogDefs: defs,
      enabled: enabled,
    );

void main() {
  group('isShortsCatalog', () {
    test('matches the shorts type, or short in the id or name', () {
      expect(isShortsCatalog(type: 'shorts', id: 'x', name: 'Anything'), isTrue);
      expect(isShortsCatalog(type: 'series', id: 'pdshorts', name: 'Silent films'), isTrue);
      expect(isShortsCatalog(type: 'movie', id: 'top', name: 'Film Shorts'), isTrue);
      expect(isShortsCatalog(type: 'movie', id: 'top', name: 'Top movies'), isFalse);
    });
  });

  group('shortsCatalogs', () {
    test('collects one row per catalog and skips disabled or non-catalog addons', () {
      final addons = [
        _addon(defs: const [
          AddonCatalog(type: 'series', id: 'pdshorts', name: 'Silent shorts'),
          AddonCatalog(type: 'movie', id: 'top', name: 'Top movies'),
        ]),
        _addon(url: 'https://off.example', enabled: false, defs: const [
          AddonCatalog(type: 'shorts', id: 's', name: 'Off'),
        ]),
        _addon(url: 'https://nostream.example', resources: const ['stream'], defs: const [
          AddonCatalog(type: 'shorts', id: 's', name: 'No catalog'),
        ]),
      ];
      final rows = shortsCatalogs(addons);
      expect(rows, hasLength(1));
      expect(rows.single.title, 'Silent shorts');
      expect(rows.single.catalog.id, 'pdshorts');
    });

    test('the same catalog id from two types is listed once per addon', () {
      final addon = _addon(defs: const [
        AddonCatalog(type: 'shorts', id: 'movies', name: 'Shorts'),
        AddonCatalog(type: 'movie', id: 'movies', name: 'Short movies'),
      ]);
      expect(shortsCatalogs([addon]), hasLength(1));
    });
  });

  group('Addon catalog protocol', () {
    test('fetchManifest stores structured catalog definitions', () async {
      final client = AddonClient(httpClient: MockClient((_) async => _json({
            'id': 'public.domain.classics',
            'name': 'Public Domain Classics',
            'version': '1.0.0',
            'types': ['movie', 'series'],
            'resources': ['catalog', 'stream'],
            'catalogs': [
              {'type': 'movie', 'id': 'movies', 'name': 'Classic films'},
              {'type': 'series', 'id': 'pdshorts', 'name': 'Silent shorts'},
            ],
          })));
      final addon = await client.fetchManifest('https://pd.example');
      expect(addon.catalogDefs, hasLength(2));
      expect(addon.catalogDefs[1].type, 'series');
      expect(addon.catalogDefs[1].id, 'pdshorts');
      expect(addon.catalogDefs[1].name, 'Silent shorts');
      expect(addon.catalogs.first, 'movie · Classic films');
      final restored = Addon.tryFromJson(addon.toJson())!;
      expect(restored.catalogDefs, hasLength(2));
      expect(restored.catalogDefs[1].id, 'pdshorts');
    });

    test('fetchCatalog requests the catalog and maps metas to MediaItems', () async {
      final client = AddonClient(httpClient: MockClient((request) async {
        expect(request.url.path, '/catalog/series/pdshorts.json');
        return _json({
          'metas': [
            {
              'id': 'tt0000001',
              'type': 'series',
              'name': 'Silent Short',
              'poster': 'https://img.example/short.jpg',
              'background': 'https://img.example/short-bg.jpg',
              'description': 'A short film.',
              'releaseInfo': '1920',
              'imdbRating': '7.5',
              'genres': ['Comedy'],
            },
            {'id': 'tt0000002', 'name': ''},
          ],
        });
      }));
      final addon = _addon(defs: const [AddonCatalog(type: 'series', id: 'pdshorts', name: 'Silent shorts')]);
      final items = await client.fetchCatalog(addon, type: 'series', id: 'pdshorts');
      expect(items, hasLength(1));
      final item = items.single;
      expect(item.title, 'Silent Short');
      expect(item.posterUrl, 'https://img.example/short.jpg');
      expect(item.backdropUrl, 'https://img.example/short-bg.jpg');
      expect(item.year, '1920');
      expect(item.voteAverage, 7.5);
      expect(item.genres, ['Comedy']);
      expect(item.stremioIdOverride, 'tt0000001');
      expect(item.stremioType, 'series');
      expect(item.key, 'stremio:tv:tt0000001');
    });

    test('an addon without the catalog resource is not asked', () async {
      var called = false;
      final client = AddonClient(httpClient: MockClient((_) async {
        called = true;
        return _json({'metas': <Object>[]});
      }));
      final items = await client.fetchCatalog(_addon(resources: const ['stream']), type: 'movie', id: 'top');
      expect(items, isEmpty);
      expect(called, isFalse);
    });
  });

  test('tryFromStremio maps full image urls, keeps the addon id and never collides with TMDB keys', () {
    final first = MediaItem.tryFromStremio({
      'id': 'tt111',
      'name': 'Film One',
      'poster': 'https://img.example/1.jpg',
      'releaseInfo': '1999',
    }, streamType: 'movie')!;
    final second = MediaItem.tryFromStremio({
      'id': 'tt222',
      'name': 'Film Two',
    }, streamType: 'movie')!;
    expect(first.key, 'stremio:movie:tt111');
    expect(second.key, 'stremio:movie:tt222');
    expect(first.key == second.key, isFalse);
    expect(MediaItem.tryFromStremio({'id': '', 'name': 'x'}, streamType: 'movie'), isNull);
    final restored = MediaItem.fromJson(first.toJson());
    expect(restored.key, first.key);
    expect(restored.posterUrl, 'https://img.example/1.jpg');
    expect(restored.stremioId, 'tt111');
  });
}
