import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../theme/praha_theme.dart';
import 'builtin_tmdb.dart';
import 'live_smart_channels.dart';
import 'radio_service.dart';
import 'tmdb_client.dart';
import 'xtream_service.dart';

const String kAppVersion = '3.3.0';

/// One unmodifiable snapshot of everything the Settings screen owns.
@immutable
class AppSettings {
  final String tmdbKey;
  final String accentId;
  final bool reduceMotion;
  final List<Addon> addons;
  final List<String> playlists;

  const AppSettings({
    this.tmdbKey = '',
    this.accentId = 'aurora',
    this.reduceMotion = false,
    this.addons = const [],
    this.playlists = const [],
  });

  PrahaPalette get palette => PrahaPalette.byId(accentId);

  AppSettings copyWith({
    String? tmdbKey,
    String? accentId,
    bool? reduceMotion,
    List<Addon>? addons,
    List<String>? playlists,
  }) =>
      AppSettings(
        tmdbKey: tmdbKey ?? this.tmdbKey,
        accentId: accentId ?? this.accentId,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        addons: addons ?? this.addons,
        playlists: playlists ?? this.playlists,
      );

  Map<String, dynamic> toJson() => {
        'tmdb_key': tmdbKey,
        'accent_id': accentId,
        'reduce_motion': reduceMotion,
        'addons': addons.map((a) => a.toJson()).toList(),
        'playlists': playlists,
      };

  static AppSettings fromJson(Map<String, dynamic> json) => AppSettings(
        tmdbKey: (json['tmdb_key'] as String?) ?? '',
        accentId: (json['accent_id'] as String?) ?? 'aurora',
        reduceMotion: (json['reduce_motion'] as bool?) ?? false,
        addons: (json['addons'] as List?)
                ?.whereType<Map>()
                .map((entry) => Addon.tryFromJson(Map<String, dynamic>.from(entry)))
                .whereType<Addon>()
                .toList() ??
            const [],
        playlists: (json['playlists'] as List?)?.whereType<String>().toList() ?? const [],
      );
}

/// Where the manga reader left off — one entry per title, newest first.
@immutable
class RecentManga {
  final String mangaId;
  final String title;
  final String chapterId;
  final String chapterTitle;
  final String? coverUrl;
  final int updatedAt;

  const RecentManga({
    required this.mangaId,
    required this.title,
    required this.chapterId,
    required this.chapterTitle,
    this.coverUrl,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'manga_id': mangaId,
        'title': title,
        'chapter_id': chapterId,
        'chapter_title': chapterTitle,
        'cover_url': coverUrl,
        'updated_at': updatedAt,
      };

  static RecentManga? tryFromJson(Map<String, dynamic> json) {
    final mangaId = json['manga_id'] as String?;
    final title = json['title'] as String?;
    final chapterId = json['chapter_id'] as String?;
    if (mangaId == null || title == null || chapterId == null) return null;
    return RecentManga(
      mangaId: mangaId,
      title: title,
      chapterId: chapterId,
      chapterTitle: (json['chapter_title'] as String?) ?? '',
      coverUrl: json['cover_url'] as String?,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }
}

/// The app's single source of truth: settings, watchlist, playback progress and
/// search history, persisted in SharedPreferences as small JSON blobs.
class AppState extends ChangeNotifier {
  AppState._(
    this._prefs,
    this._settings,
    this._watchlist,
    this._progress,
    this._searchHistory,
    this._favoriteStations,
    this._recentStations,
    this._customStations,
    this._recentManga,
    this._favoriteChannels,
    this._smartRules,
    this._xtreamPortals,
    this._telegramChannels,
  );

  static const _settingsKey = 'praha3.settings';
  static const _watchlistKey = 'praha3.watchlist';
  static const _progressKey = 'praha3.progress';
  static const _searchKey = 'praha3.search';
  static const _radioFavoritesKey = 'praha3.radio.favorites';
  static const _radioRecentsKey = 'praha3.radio.recents';
  static const _radioCustomKey = 'praha3.radio.custom';
  static const _mangaRecentKey = 'praha3.manga.recent';
  static const _liveFavoritesKey = 'praha3.live.favorites';
  static const _liveSmartKey = 'praha3.live.smart';
  static const _liveXtreamKey = 'praha3.live.xtream';
  static const _telegramKey = 'praha3.telegram.channels';

  final SharedPreferences _prefs;
  AppSettings _settings;
  final List<MediaItem> _watchlist;
  final Map<String, WatchProgress> _progress;
  final List<String> _searchHistory;
  final List<RadioStation> _favoriteStations;
  final List<RadioStation> _recentStations;
  final List<RadioStation> _customStations;
  final List<RecentManga> _recentManga;
  final List<IptvChannel> _favoriteChannels;
  final List<SmartChannelRule> _smartRules;
  final List<XtreamPortal> _xtreamPortals;
  final List<String> _telegramChannels;

  TmdbClient? _tmdbClient;
  String _tmdbKeyCached = '';

  static Future<AppState> load() async {
    final prefs = await SharedPreferences.getInstance();
    return AppState.fromPrefs(prefs);
  }

  /// Synchronous factory for tests and for the already-loaded bootstrap path.
  factory AppState.fromPrefs(SharedPreferences prefs) {
    AppSettings settings;
    try {
      final raw = prefs.getString(_settingsKey);
      settings = raw == null
          ? const AppSettings()
          : AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      settings = const AppSettings();
    }

    final watchlist = <MediaItem>[];
    try {
      final raw = prefs.getString(_watchlistKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final item = MediaItem.fromJson(Map<String, dynamic>.from(entry));
            if (item.title.isNotEmpty) watchlist.add(item);
          }
        }
      }
    } catch (_) {
      watchlist.clear();
    }

    final progress = <String, WatchProgress>{};
    try {
      final raw = prefs.getString(_progressKey);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((key, value) {
          if (key is String && value is Map) {
            final entry = WatchProgress.tryFromJson(Map<String, dynamic>.from(value));
            if (entry != null) progress[key] = entry;
          }
        });
      }
    } catch (_) {
      progress.clear();
    }

    final history = <String>[];
    try {
      final raw = prefs.getString(_searchKey);
      if (raw != null) history.addAll((jsonDecode(raw) as List).whereType<String>());
    } catch (_) {
      history.clear();
    }

    List<RadioStation> readStations(String key) {
      final stations = <RadioStation>[];
      try {
        final raw = prefs.getString(key);
        if (raw != null) {
          for (final entry in jsonDecode(raw) as List) {
            if (entry is Map) {
              final station = RadioStation.tryFromJson(Map<String, dynamic>.from(entry));
              if (station != null) stations.add(station);
            }
          }
        }
      } catch (_) {
        stations.clear();
      }
      return stations;
    }

    final recentManga = <RecentManga>[];
    try {
      final raw = prefs.getString(_mangaRecentKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final item = RecentManga.tryFromJson(Map<String, dynamic>.from(entry));
            if (item != null) recentManga.add(item);
          }
        }
      }
    } catch (_) {
      recentManga.clear();
    }

    final favoriteChannels = <IptvChannel>[];
    try {
      final raw = prefs.getString(_liveFavoritesKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final channel = IptvChannel.tryFromJson(Map<String, dynamic>.from(entry));
            if (channel != null) favoriteChannels.add(channel);
          }
        }
      }
    } catch (_) {
      favoriteChannels.clear();
    }

    final smartRules = <SmartChannelRule>[];
    try {
      final raw = prefs.getString(_liveSmartKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final rule = SmartChannelRule.tryFromJson(Map<String, dynamic>.from(entry));
            if (rule != null) smartRules.add(rule);
          }
        }
      }
    } catch (_) {
      smartRules.clear();
    }

    final portals = <XtreamPortal>[];
    try {
      final raw = prefs.getString(_liveXtreamKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final portal = XtreamPortal.tryFromJson(Map<String, dynamic>.from(entry));
            if (portal != null) portals.add(portal);
          }
        }
      }
    } catch (_) {
      portals.clear();
    }

    final telegramChannels = <String>[];
    try {
      final raw = prefs.getString(_telegramKey);
      if (raw != null) telegramChannels.addAll((jsonDecode(raw) as List).whereType<String>());
    } catch (_) {
      telegramChannels.clear();
    }

    final state = AppState._(
      prefs,
      settings,
      watchlist,
      progress,
      history,
      readStations(_radioFavoritesKey),
      readStations(_radioRecentsKey),
      readStations(_radioCustomKey),
      recentManga,
      favoriteChannels,
      smartRules,
      portals,
      telegramChannels,
    );
    PrahaMotion.reduceMotion = settings.reduceMotion;
    return state;
  }

  List<IptvChannel> get favoriteChannels => List.unmodifiable(_favoriteChannels);
  List<SmartChannelRule> get smartRules => List.unmodifiable(_smartRules);
  List<XtreamPortal> get xtreamPortals => List.unmodifiable(_xtreamPortals);
  List<String> get telegramChannels => List.unmodifiable(_telegramChannels);

  bool isFavoriteChannel(String url) => _favoriteChannels.any((channel) => channel.url == url);

  void toggleFavoriteChannel(IptvChannel channel) {
    final index = _favoriteChannels.indexWhere((entry) => entry.url == channel.url);
    if (index >= 0) {
      _favoriteChannels.removeAt(index);
    } else {
      _favoriteChannels.insert(0, channel);
    }
    _prefs.setString(_liveFavoritesKey, jsonEncode([for (final c in _favoriteChannels) c.toJson()]));
    notifyListeners();
  }

  /// Adds a smart group, replacing one with the same label — the words are the
  /// group, so the same name never makes a second chip.
  void addSmartRule(String label, List<String> keywords, {List<String> exclude = const []}) {
    final cleanLabel = label.trim();
    final cleanKeywords = keywords.map((k) => k.trim()).where((k) => k.isNotEmpty).toList();
    if (cleanLabel.isEmpty || cleanKeywords.isEmpty) return;
    final rule = SmartChannelRule.fromLabel(cleanLabel, cleanKeywords, exclude: exclude);
    final next = [
      ..._smartRules.where((existing) => existing.id != rule.id),
      rule,
    ];
    _smartRules
      ..clear()
      ..addAll(next);
    _prefs.setString(_liveSmartKey, jsonEncode([for (final r in _smartRules) r.toJson()]));
    notifyListeners();
  }

  void removeSmartRule(String id) {
    final before = _smartRules.length;
    _smartRules.removeWhere((rule) => rule.id == id);
    if (_smartRules.length == before) return;
    _prefs.setString(_liveSmartKey, jsonEncode([for (final r in _smartRules) r.toJson()]));
    notifyListeners();
  }

  void addXtreamPortal({required String name, required String host, required String username, required String password}) {
    final cleanHost = host.trim();
    final cleanUser = username.trim();
    if (cleanHost.isEmpty || cleanUser.isEmpty) return;
    final portal = XtreamPortal(
      id: 'xtream:${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      host: cleanHost,
      username: cleanUser,
      password: password.trim(),
    );
    _xtreamPortals.add(portal);
    _prefs.setString(_liveXtreamKey, jsonEncode([for (final p in _xtreamPortals) p.toJson()]));
    notifyListeners();
  }

  void removeXtreamPortal(String id) {
    final before = _xtreamPortals.length;
    _xtreamPortals.removeWhere((portal) => portal.id == id);
    if (_xtreamPortals.length == before) return;
    _prefs.setString(_liveXtreamKey, jsonEncode([for (final p in _xtreamPortals) p.toJson()]));
    notifyListeners();
  }

  void addTelegramChannel(String channel) {
    final clean = channel.trim().replaceFirst(RegExp(r'^@'), '');
    if (clean.isEmpty || _telegramChannels.any((c) => c.toLowerCase() == clean.toLowerCase())) return;
    _telegramChannels.insert(0, clean);
    _prefs.setString(_telegramKey, jsonEncode(_telegramChannels));
    notifyListeners();
  }

  void removeTelegramChannel(String channel) {
    final before = _telegramChannels.length;
    _telegramChannels.removeWhere((c) => c.toLowerCase() == channel.toLowerCase());
    if (_telegramChannels.length == before) return;
    _prefs.setString(_telegramKey, jsonEncode(_telegramChannels));
    notifyListeners();
  }

  List<RadioStation> get favoriteStations => List.unmodifiable(_favoriteStations);
  List<RadioStation> get recentStations => List.unmodifiable(_recentStations);
  List<RadioStation> get customStations => List.unmodifiable(_customStations);
  List<RecentManga> get recentManga => List.unmodifiable(_recentManga);

  bool isFavoriteStation(String id) => _favoriteStations.any((station) => station.id == id);

  void toggleFavoriteStation(RadioStation station) {
    final index = _favoriteStations.indexWhere((entry) => entry.id == station.id);
    if (index >= 0) {
      _favoriteStations.removeAt(index);
    } else {
      _favoriteStations.insert(0, station);
    }
    _prefs.setString(_radioFavoritesKey, jsonEncode([for (final s in _favoriteStations) s.toJson()]));
    notifyListeners();
  }

  void addRecentStation(RadioStation station) {
    if (station.source == 'custom') return;
    _recentStations.removeWhere((entry) => entry.id == station.id);
    _recentStations.insert(0, station);
    if (_recentStations.length > 12) _recentStations.removeRange(12, _recentStations.length);
    _prefs.setString(_radioRecentsKey, jsonEncode([for (final s in _recentStations) s.toJson()]));
    notifyListeners();
  }

  void addCustomStation({required String name, required String url}) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) return;
    final cleanName = name.trim().isEmpty ? cleanUrl : name.trim();
    final station = RadioStation(
      id: 'custom:${DateTime.now().millisecondsSinceEpoch}',
      name: cleanName,
      streamUrl: cleanUrl,
      genre: 'My stream',
      source: 'custom',
    );
    _customStations.insert(0, station);
    _prefs.setString(_radioCustomKey, jsonEncode([for (final s in _customStations) s.toJson()]));
    notifyListeners();
  }

  void removeCustomStation(String id) {
    final before = _customStations.length;
    _customStations.removeWhere((station) => station.id == id);
    if (_customStations.length == before) return;
    _prefs.setString(_radioCustomKey, jsonEncode([for (final s in _customStations) s.toJson()]));
    notifyListeners();
  }

  void recordMangaRead(RecentManga entry) {
    _recentManga.removeWhere((item) => item.mangaId == entry.mangaId);
    _recentManga.insert(0, entry);
    if (_recentManga.length > 8) _recentManga.removeRange(8, _recentManga.length);
    _prefs.setString(_mangaRecentKey, jsonEncode([for (final item in _recentManga) item.toJson()]));
    notifyListeners();
  }

  AppSettings get settings => _settings;
  List<MediaItem> get watchlist => List.unmodifiable(_watchlist);
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  /// Continue-watching entries, newest first.
  List<WatchProgress> get continueWatching {
    final entries = _progress.values.where((entry) => entry.progress < 0.97 && entry.position >= 5).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return entries;
  }

  List<Addon> get addons => List.unmodifiable(_settings.addons);

  List<String> get playlists => List.unmodifiable(_settings.playlists);

  /// The key TMDB requests actually use: the user's own key when they set one,
  /// otherwise the key shipped with the build (the same one FlockPlay and
  /// PrahaPlay carry) so Home and Discover work on first launch.
  String get tmdbKey => _settings.tmdbKey.isNotEmpty ? _settings.tmdbKey : kBuiltInTmdbKey;

  bool get hasTmdb => tmdbKey.isNotEmpty;

  /// True while the built-in key is answering — no personal key is set.
  bool get usingBuiltInTmdb => _settings.tmdbKey.isEmpty && kBuiltInTmdbKey.isNotEmpty;

  TmdbClient? get tmdb {
    final key = tmdbKey;
    if (key.isEmpty) return null;
    if (_tmdbClient == null || _tmdbKeyCached != key) {
      _tmdbClient?.dispose();
      _tmdbClient = TmdbClient(key);
      _tmdbKeyCached = key;
    }
    return _tmdbClient;
  }

  void _saveSettings() {
    PrahaMotion.reduceMotion = _settings.reduceMotion;
    _prefs.setString(_settingsKey, jsonEncode(_settings.toJson()));
    notifyListeners();
  }

  Future<void> saveTmdbKey(String key) async {
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      _settings = _settings.copyWith(tmdbKey: '');
      _saveSettings();
      return;
    }
    final probe = TmdbClient(trimmed);
    try {
      await probe.validate();
    } finally {
      probe.dispose();
    }
    _settings = _settings.copyWith(tmdbKey: trimmed);
    _saveSettings();
  }

  void setAccent(String accentId) {
    if (_settings.accentId == accentId) return;
    _settings = _settings.copyWith(accentId: accentId);
    _saveSettings();
  }

  void setReduceMotion(bool value) {
    if (_settings.reduceMotion == value) return;
    _settings = _settings.copyWith(reduceMotion: value);
    _saveSettings();
  }

  // ---- Watchlist -----------------------------------------------------------

  bool isInWatchlist(MediaItem item) => _watchlist.any((entry) => entry.key == item.key);

  /// Adds or removes a title. Returns true when it is now in the watchlist.
  bool toggleWatchlist(MediaItem item) {
    final index = _watchlist.indexWhere((entry) => entry.key == item.key);
    bool added;
    if (index >= 0) {
      _watchlist.removeAt(index);
      added = false;
    } else {
      _watchlist.insert(0, item);
      added = true;
    }
    _prefs.setString(_watchlistKey, jsonEncode(_watchlist.map((e) => e.toJson()).toList()));
    notifyListeners();
    return added;
  }

  void removeFromWatchlist(MediaItem item) {
    final before = _watchlist.length;
    _watchlist.removeWhere((entry) => entry.key == item.key);
    if (_watchlist.length == before) return;
    _prefs.setString(_watchlistKey, jsonEncode(_watchlist.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  // ---- Playback progress ---------------------------------------------------

  WatchProgress? progressFor(MediaItem item) => _progress[item.key];

  void saveProgress(MediaItem media, double position, double duration, {String? episodeLabel}) {
    if (duration <= 0 || position.isNaN) return;
    if (position / duration >= 0.97) {
      _progress.remove(media.key);
    } else if (position < 5) {
      return;
    } else {
      _progress[media.key] = WatchProgress(
        media: media,
        position: position,
        duration: duration,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        episodeLabel: episodeLabel,
      );
      if (_progress.length > 40) {
        final sorted = _progress.entries.toList()..sort((a, b) => a.value.updatedAt.compareTo(b.value.updatedAt));
        for (final entry in sorted.take(_progress.length - 40)) {
          _progress.remove(entry.key);
        }
      }
    }
    final payload = {for (final entry in _progress.entries) entry.key: entry.value.toJson()};
    _prefs.setString(_progressKey, jsonEncode(payload));
    notifyListeners();
  }

  void clearProgress(MediaItem item) {
    if (_progress.remove(item.key) == null) return;
    final payload = {for (final entry in _progress.entries) entry.key: entry.value.toJson()};
    _prefs.setString(_progressKey, jsonEncode(payload));
    notifyListeners();
  }

  // ---- Search history --------------------------------------------------------

  void addSearchTerm(String term) {
    final clean = term.trim();
    if (clean.length < 2) return;
    _searchHistory.remove(clean);
    _searchHistory.insert(0, clean);
    if (_searchHistory.length > 10) _searchHistory.removeRange(10, _searchHistory.length);
    _prefs.setString(_searchKey, jsonEncode(_searchHistory));
    notifyListeners();
  }

  void clearSearchHistory() {
    if (_searchHistory.isEmpty) return;
    _searchHistory.clear();
    _prefs.setString(_searchKey, jsonEncode(_searchHistory));
    notifyListeners();
  }

  // ---- Addons ----------------------------------------------------------------

  bool hasAddon(String manifestUrl) => _settings.addons.any((a) => a.manifestUrl == manifestUrl);

  void addAddon(Addon addon) {
    final existing = _settings.addons.indexWhere((a) => a.manifestUrl == addon.manifestUrl);
    final next = [..._settings.addons];
    if (existing >= 0) {
      next[existing] = addon.copyWith(enabled: true);
    } else {
      next.add(addon);
    }
    _settings = _settings.copyWith(addons: next);
    _saveSettings();
  }

  void updateAddon(Addon addon) {
    final next = _settings.addons.map((a) => a.manifestUrl == addon.manifestUrl ? addon : a).toList();
    _settings = _settings.copyWith(addons: next);
    _saveSettings();
  }

  void removeAddon(String manifestUrl) {
    final next = _settings.addons.where((a) => a.manifestUrl != manifestUrl).toList();
    if (next.length == _settings.addons.length) return;
    _settings = _settings.copyWith(addons: next);
    _saveSettings();
  }

  // ---- M3U playlists -----------------------------------------------------------

  void addPlaylist(String url) {
    final clean = url.trim();
    if (clean.isEmpty || _settings.playlists.contains(clean)) return;
    _settings = _settings.copyWith(playlists: [..._settings.playlists, clean]);
    _saveSettings();
  }

  void removePlaylist(String url) {
    final next = _settings.playlists.where((entry) => entry != url).toList();
    if (next.length == _settings.playlists.length) return;
    _settings = _settings.copyWith(playlists: next);
    _saveSettings();
  }

  @override
  void dispose() {
    _tmdbClient?.dispose();
    super.dispose();
  }
}
