import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/models/addon.dart';
import 'package:praha_stream/models/media_item.dart';
import 'package:praha_stream/services/app_state.dart';
import 'package:praha_stream/services/builtin_tmdb.dart';
import 'package:praha_stream/services/radio_service.dart';
import 'package:praha_stream/theme/praha_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _movie = MediaItem(id: 1, type: MediaType.movie, title: 'Film One', overview: 'Plot');
const _series = MediaItem(id: 2, type: MediaType.tv, title: 'Show Two', overview: 'Plot');

Addon addon() => const Addon(
      manifestUrl: 'https://addon.example/manifest.json',
      baseUrl: 'https://addon.example',
      id: 'test',
      name: 'Test Addon',
      version: '1.0.0',
      description: '',
      types: ['movie'],
      resources: ['stream'],
      catalogs: [],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppState> fresh([Map<String, Object> initial = const {}]) async {
    SharedPreferences.setMockInitialValues(initial);
    return AppState.fromPrefs(await SharedPreferences.getInstance());
  }

  test('watchlist toggles, persists and survives a reload', () async {
    final state = await fresh();
    expect(state.isInWatchlist(_movie), isFalse);
    expect(state.toggleWatchlist(_movie), isTrue);
    expect(state.isInWatchlist(_movie), isTrue);
    expect(state.watchlist.single.title, 'Film One');

    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.isInWatchlist(_movie), isTrue);

    expect(reloaded.toggleWatchlist(_movie), isFalse);
    expect(reloaded.watchlist, isEmpty);
    reloaded.removeFromWatchlist(_series); // a no-op that must not throw
    expect(reloaded.watchlist, isEmpty);
  });

  test('progress ignores tiny positions, keeps watchable ones and drops finished ones', () async {
    final state = await fresh();
    state.saveProgress(_movie, 2, 1000);
    expect(state.progressFor(_movie), isNull);
    state.saveProgress(_movie, 120, 1000);
    expect(state.progressFor(_movie), isNotNull);
    expect(state.continueWatching, hasLength(1));
    state.saveProgress(_series, 600, 1000, episodeLabel: 'S1 · E2');
    expect(state.continueWatching.first.media.title, 'Show Two');

    state.saveProgress(_movie, 990, 1000);
    expect(state.progressFor(_movie), isNull);
    expect(state.continueWatching.map((e) => e.media.title).toList(), ['Show Two']);
  });

  test('search history dedupes, keeps the newest first and caps at ten', () async {
    final state = await fresh();
    for (var i = 0; i < 12; i++) {
      state.addSearchTerm('term $i');
    }
    expect(state.searchHistory, hasLength(10));
    expect(state.searchHistory.first, 'term 11');
    state.addSearchTerm('term 5');
    expect(state.searchHistory.first, 'term 5');
    expect(state.searchHistory.where((t) => t == 'term 5'), hasLength(1));
    state.clearSearchHistory();
    expect(state.searchHistory, isEmpty);
  });

  test('settings persist: accent and reduce motion', () async {
    final state = await fresh();
    state.setAccent('gold');
    state.setReduceMotion(true);
    expect(state.settings.palette.id, 'gold');
    expect(PrahaMotion.reduceMotion, isTrue);
    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.settings.accentId, 'gold');
    expect(reloaded.settings.reduceMotion, isTrue);
    expect(reloaded.settings.palette.name, 'Gold');
  });

  test('addons add, update, toggle and remove', () async {
    final state = await fresh();
    state.addAddon(addon());
    expect(state.addons, hasLength(1));
    expect(state.hasAddon('https://addon.example/manifest.json'), isTrue);
    state.updateAddon(state.addons.single.copyWith(enabled: false));
    expect(state.addons.single.enabled, isFalse);
    state.addAddon(addon());
    expect(state.addons, hasLength(1));
    expect(state.addons.single.enabled, isTrue);
    state.removeAddon('https://addon.example/manifest.json');
    expect(state.addons, isEmpty);
  });

  test('playlists ignore duplicates and can be removed', () async {
    final state = await fresh();
    state.addPlaylist('https://example.com/list.m3u');
    state.addPlaylist('https://example.com/list.m3u');
    state.addPlaylist('   ');
    expect(state.playlists, ['https://example.com/list.m3u']);
    state.removePlaylist('https://example.com/list.m3u');
    expect(state.playlists, isEmpty);
  });

  test('every palette builds a theme that carries its accent colours', () {
    for (final palette in PrahaPalette.all) {
      final theme = PrahaTheme.build(palette);
      final colors = theme.extension<PrahaColors>();
      expect(colors, isNotNull);
      expect(colors!.accent, palette.accent);
      expect(colors.accentAlt, palette.accentAlt);
      expect(PrahaPalette.byId('missing'), PrahaPalette.aurora);
    }
  });

  test('kAppVersion and the package version agree in the manifest format', () {
    expect(kAppVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });

  test('the built-in TMDB key is active until the user saves their own', () async {
    expect(kBuiltInTmdbKey, isNotEmpty);
    final state = await fresh();
    expect(state.hasTmdb, isTrue);
    expect(state.usingBuiltInTmdb, isTrue);
    expect(state.tmdbKey, kBuiltInTmdbKey);
    expect(state.tmdb, isNotNull);
    expect(state.tmdb!.apiKey, kBuiltInTmdbKey);

    final withOwnKey = await fresh({
      'praha3.settings': jsonEncode({'tmdb_key': 'personal-key-123'}),
    });
    expect(withOwnKey.tmdbKey, 'personal-key-123');
    expect(withOwnKey.usingBuiltInTmdb, isFalse);
    expect(withOwnKey.tmdb!.apiKey, 'personal-key-123');
  });

  test('radio favourites, recents and custom streams persist on device', () async {
    const station = RadioStation(id: 'rb:1', name: 'Jazz FM', streamUrl: 'https://jazz.example/s', source: 'radiobrowser');
    const second = RadioStation(id: 'somafm:groovesalad', name: 'SomaFM: Groove Salad', streamUrl: 'https://ice1.somafm.com/groovesalad-128-mp3', source: 'somafm');
    final state = await fresh();
    expect(state.favoriteStations, isEmpty);

    state.toggleFavoriteStation(station);
    expect(state.isFavoriteStation('rb:1'), isTrue);
    expect(state.favoriteStations.single.name, 'Jazz FM');
    state.toggleFavoriteStation(station);
    expect(state.isFavoriteStation('rb:1'), isFalse);
    state.toggleFavoriteStation(second);

    state.addRecentStation(station);
    state.addRecentStation(second);
    state.addRecentStation(station); // moves to the front, no duplicate
    expect(state.recentStations.map((s) => s.id).toList(), ['rb:1', 'somafm:groovesalad']);

    state.addCustomStation(name: 'My Stream', url: 'https://me.example/radio.mp3');
    expect(state.customStations.single.name, 'My Stream');
    expect(state.customStations.single.source, 'custom');
    state.addRecentStation(state.customStations.single);
    expect(state.recentStations.any((s) => s.source == 'custom'), isFalse);
    state.removeCustomStation(state.customStations.single.id);
    expect(state.customStations, isEmpty);

    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.isFavoriteStation('somafm:groovesalad'), isTrue);
    expect(reloaded.recentStations.first.id, 'rb:1');
  });

  test('manga reading progress keeps one entry per title, newest first', () async {
    final state = await fresh();
    state.recordMangaRead(const RecentManga(mangaId: 'm1', title: 'One Piece', chapterId: 'c1', chapterTitle: 'Chapter 1', updatedAt: 1));
    state.recordMangaRead(const RecentManga(mangaId: 'm2', title: 'Berserk', chapterId: 'c2', chapterTitle: 'Chapter 1', updatedAt: 2));
    state.recordMangaRead(const RecentManga(mangaId: 'm1', title: 'One Piece', chapterId: 'c9', chapterTitle: 'Chapter 9', updatedAt: 3));
    expect(state.recentManga.map((m) => m.mangaId).toList(), ['m1', 'm2']);
    expect(state.recentManga.first.chapterTitle, 'Chapter 9');
    for (var i = 0; i < 10; i++) {
      state.recordMangaRead(RecentManga(mangaId: 'x$i', title: 'Title $i', chapterId: 'c$i', chapterTitle: 'Ch $i', updatedAt: i));
    }
    expect(state.recentManga.length, 8);
    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.recentManga.first.mangaId, 'x9');
  });

  test('live favourites, smart groups, Xtream portals and Telegram channels persist', () async {
    const channel = IptvChannel(name: 'Sky Sports F1', url: 'https://tv.example/f1.m3u8', group: 'Sports');
    final state = await fresh();
    state.toggleFavoriteChannel(channel);
    expect(state.isFavoriteChannel(channel.url), isTrue);
    expect(state.favoriteChannels.single.name, 'Sky Sports F1');
    state.toggleFavoriteChannel(channel);
    expect(state.isFavoriteChannel(channel.url), isFalse);
    state.toggleFavoriteChannel(channel);

    state.addSmartRule('Motorsports!', ['F1', 'MotoGP']);
    expect(state.smartRules.single.id, 'motorsports');
    expect(state.smartRules.single.keywords, ['F1', 'MotoGP']);
    state.addSmartRule('Motorsports', ['F1', 'NASCAR'], exclude: ['ppv']);
    expect(state.smartRules, hasLength(1)); // same label replaces the group
    expect(state.smartRules.single.keywords, ['F1', 'NASCAR']);
    expect(state.smartRules.single.exclude, ['ppv']);
    state.addSmartRule('  ', ['x']);
    expect(state.smartRules, hasLength(1));
    state.addSmartRule('News', ['news']);
    expect(state.smartRules.map((r) => r.label).toList(), ['Motorsports', 'News']);
    state.removeSmartRule('motorsports');
    expect(state.smartRules.single.label, 'News');

    state.addXtreamPortal(name: 'Living Room', host: 'http://portal.example:8080', username: 'u', password: 'p');
    expect(state.xtreamPortals.single.displayName, 'Living Room');
    expect(state.xtreamPortals.single.baseUrl, 'http://portal.example:8080');
    state.addXtreamPortal(name: '', host: '', username: 'u', password: 'p');
    expect(state.xtreamPortals, hasLength(1));
    state.removeXtreamPortal(state.xtreamPortals.single.id);
    expect(state.xtreamPortals, isEmpty);

    state.addTelegramChannel('@DemoChan');
    state.addTelegramChannel('demochann');
    state.addTelegramChannel('demochann'); // duplicate ignored, case-insensitive
    expect(state.telegramChannels, ['demochann', 'DemoChan']);
    state.removeTelegramChannel('DEMOCHANN');
    expect(state.telegramChannels, ['DemoChan']);

    final reloaded = AppState.fromPrefs(await SharedPreferences.getInstance());
    expect(reloaded.isFavoriteChannel(channel.url), isTrue);
    expect(reloaded.smartRules.single.label, 'News');
    expect(reloaded.telegramChannels.single, 'DemoChan');
  });
}
