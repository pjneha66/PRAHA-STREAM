import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../theme/praha_theme.dart';
import 'builtin_tmdb.dart';
import 'tmdb_client.dart';

const String kAppVersion = '3.0.1';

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

/// The app's single source of truth: settings, watchlist, playback progress and
/// search history, persisted in SharedPreferences as small JSON blobs.
class AppState extends ChangeNotifier {
  AppState._(this._prefs, this._settings, this._watchlist, this._progress, this._searchHistory);

  static const _settingsKey = 'praha3.settings';
  static const _watchlistKey = 'praha3.watchlist';
  static const _progressKey = 'praha3.progress';
  static const _searchKey = 'praha3.search';

  final SharedPreferences _prefs;
  AppSettings _settings;
  final List<MediaItem> _watchlist;
  final Map<String, WatchProgress> _progress;
  final List<String> _searchHistory;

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

    final state = AppState._(prefs, settings, watchlist, progress, history);
    PrahaMotion.reduceMotion = settings.reduceMotion;
    return state;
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
