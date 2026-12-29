import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/models/media_item.dart';
import 'package:praha_stream/services/books_extra_service.dart';
import 'package:praha_stream/services/reading_extras.dart';
import 'package:praha_stream/services/rule_scraper_service.dart';
import 'package:praha_stream/services/td_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('rule scraper config', () {
    test('parses a valid config and derives the same id', () {
      const json = '{"name":"MySite","baseUrl":"https://example.com","search":{"url":"/s?q={query}"}}';
      final config = RuleScraperService.parseConfig(json);
      expect(config['name'], 'MySite');
      final id = RuleScraperService.configId(config);
      expect(id.startsWith('rule_'), isTrue);
      expect(RuleScraperService.configId(config), id);
    });

    test('rejects invalid json and incomplete configs', () {
      expect(() => RuleScraperService.parseConfig('not json'), throwsFormatException);
      expect(() => RuleScraperService.parseConfig('{"baseUrl":"https://x"}'), throwsFormatException);
      expect(() => RuleScraperService.parseConfig('{"name":"X"}'), throwsFormatException);
      expect(RuleScraperService.parseConfig('{"name":"X","api":{"base":"https://x"}}')['name'], 'X');
    });
  });

  group('media item engine mapping', () {
    test('maps an AniCore record with its anime reference', () {
      final item = MediaItem.tryFromEngine({
        'id': 'anicore:attack-on-titan',
        'type': 'series',
        'title': 'Attack on Titan',
        'overview': 'Giants.',
        'poster': 'https://img/p.jpg',
        'year': '2013',
        'rating': 8.6,
        'genres': ['Action'],
        'source': 'anicore',
        'tmdbId': 1429,
        'anime': {'slug': 'attack-on-titan', 'malId': 16498, 'anilistId': 16498, 'episodeCount': 25},
      });
      expect(item, isNotNull);
      expect(item!.type, MediaType.tv);
      expect(item.streamTypeOverride, 'series');
      expect(item.id, 1429);
      expect(item.anime?['malId'], 16498);
      expect(item.genres, ['Action']);
      final engine = item.toEngineJson();
      expect(engine['tmdbId'], 1429);
      expect(engine['anime'], isA<Map>());
      expect(engine['type'], 'series');
    });

    test('maps an ecosystem record with provider ids', () {
      final item = MediaItem.tryFromEngine({
        'id': 'sora|mod:abc',
        'type': 'movie',
        'title': 'Film',
        'poster': 'https://img/f.jpg',
        'providerId': 'sora|mod',
        'providerMediaId': 'abc',
      });
      expect(item!.type, MediaType.movie);
      expect(item.providerId, 'sora|mod');
      expect(item.providerMediaId, 'abc');
      expect(item.stremioIdOverride, 'sora|mod:abc');
    });

    test('parses a duration label into minutes', () {
      final item = MediaItem.tryFromEngine({
        'id': 'x',
        'type': 'movie',
        'title': 'T',
        'runtime': '1h 35m',
      });
      expect(item!.runtime, 95);
    });
  });

  group('book extras parsing', () {
    test('bookracy book keeps its download and format', () {
      final book = BookracyBook.tryFromJson({
        'id': 'bookracy-abc',
        'title': 'Dune',
        'authors': ['Frank Herbert'],
        'downloadUrl': 'https://bookracy.com/md5/abc',
        'bookracyFiletype': 'epub',
        'bookracySize': '2 MB',
        'year': '1965',
      });
      expect(book, isNotNull);
      expect(book!.authorsLabel, 'Frank Herbert');
      expect(book.format, 'epub');
      expect(book.size, '2 MB');
    });

    test('book site title requires an id and a title', () {
      expect(BookSiteTitle.tryFromJson({'id': '', 'title': 'X'}), isNull);
      final parsed = BookSiteTitle.tryFromJson({'id': 'annasarchive:/md5/1', 'title': 'Dune', 'poster': 'https://x/p.jpg'});
      expect(parsed!.slug, 'annasarchive:/md5/1');
    });
  });

  group('novel sources and positions', () {
    test('a source is on by default and toggling turns it off and back on', () async {
      expect(await NovelSourcesService.readDisabled(), isEmpty);
      final off = await NovelSourcesService.toggle('readnovelfull');
      expect(off, ['readnovelfull']);
      expect(NovelSourcesService.isEnabled('readnovelfull', off), isFalse);
      expect(NovelSourcesService.isEnabled('standardebooks', off), isTrue);
      final on = await NovelSourcesService.toggle('readnovelfull');
      expect(on, isEmpty);
      await NovelSourcesService.toggle('novgo');
      await NovelSourcesService.enableAll();
      expect(await NovelSourcesService.readDisabled(), isEmpty);
    });

    test('a chapter position is saved and read back per chapter', () async {
      await NovelPositionService.save('book', 'chapter-1', 42);
      expect(await NovelPositionService.read('book', 'chapter-1'), 42);
      expect(await NovelPositionService.read('book', 'chapter-2'), 0);
      await NovelPositionService.save('book', 'chapter-1', 7);
      expect(await NovelPositionService.read('book', 'chapter-1'), 7);
      await NovelPositionService.clear('book', 'chapter-1');
      expect(await NovelPositionService.read('book', 'chapter-1'), 0);
    });

    test('positions are capped at 400 entries, dropping the oldest', () async {
      for (var i = 0; i < 420; i++) {
        await NovelPositionService.save('book', 'c$i', 1);
      }
      expect(await NovelPositionService.read('book', 'c0'), 0);
      expect(await NovelPositionService.read('book', 'c419'), 1);
    });
  });

  group('telegram player state', () {
    test('parses the native answer', () {
      final state = TdPlayerState.parse('{"positionMs":1500,"durationMs":60000,"paused":false,"ended":false,"error":null}');
      expect(state.positionMs, 1500);
      expect(state.durationMs, 60000);
      expect(state.paused, isFalse);
      expect(state.error, isNull);
      final bad = TdPlayerState.parse('nonsense');
      expect(bad.paused, isTrue);
    });
  });
}
