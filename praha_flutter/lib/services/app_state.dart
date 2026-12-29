import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../theme/praha_theme.dart';
import 'builtin_tmdb.dart';
import 'live_smart_channels.dart';
import 'mdblist_service.dart';
import 'profile_pin.dart';
import 'radio_service.dart';
import 'tmdb_client.dart';
import 'xtream_service.dart';

const String kAppVersion = '5.2.0';

/// One profile on this device: its own name, avatar and PIN, and its own slice
/// of the app's data (watchlist, progress, sources, settings).
@immutable
class ProfileInfo {
  final String id;
  final String name;
  final String emoji;
  final String pinHash;

  const ProfileInfo({required this.id, required this.name, this.emoji = '🦉', this.pinHash = ''});

  bool get hasPin => pinHash.isNotEmpty;

  ProfileInfo copyWith({String? name, String? emoji, String? pinHash}) => ProfileInfo(
        id: id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        pinHash: pinHash ?? this.pinHash,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'emoji': emoji, 'pin': pinHash};

  static ProfileInfo? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] as String?)?.trim();
    final name = (json['name'] as String?)?.trim();
    if (id == null || id.isEmpty || name == null || name.isEmpty) return null;
    final emoji = ((json['emoji'] as String?) ?? '🦉').trim();
    return ProfileInfo(
      id: id,
      name: name,
      emoji: emoji.isEmpty ? '🦉' : emoji,
      pinHash: (json['pin'] as String?) ?? '',
    );
  }
}

/// One unmodifiable snapshot of everything the Settings screen owns.
@immutable
class AppSettings {
  final String tmdbKey;
  final String accentId;
  final bool reduceMotion;
  final bool preferMpv;
  final List<Addon> addons;
  final List<String> playlists;
  final bool useFilmScrapers;
  final List<String> disabledFilmSources;
  final bool usePlaytorrio;
  final String debridProvider;
  final String debridKey;
  final String mdblistKey;
  final String traktToken;
  final String traktClientId;
  final String simklToken;
  final String simklClientId;
  final String updateChannel;
  final bool imdxEnabled;
  final String imdxBaseUrl;
  final String imdxApiKey;

  const AppSettings({
    this.tmdbKey = '',
    this.accentId = 'aurora',
    this.reduceMotion = false,
    this.preferMpv = false,
    this.addons = const [],
    this.playlists = const [],
    this.useFilmScrapers = true,
    this.disabledFilmSources = const [],
    this.usePlaytorrio = true,
    this.debridProvider = 'none',
    this.debridKey = '',
    this.mdblistKey = '',
    this.traktToken = '',
    this.traktClientId = '',
    this.simklToken = '',
    this.simklClientId = '',
    this.updateChannel = 'beta',
    this.imdxEnabled = false,
    this.imdxBaseUrl = '',
    this.imdxApiKey = '',
  });

  PrahaPalette get palette => PrahaPalette.byId(accentId);

  AppSettings copyWith({
    String? tmdbKey,
    String? accentId,
    bool? reduceMotion,
    bool? preferMpv,
    List<Addon>? addons,
    List<String>? playlists,
    bool? useFilmScrapers,
    List<String>? disabledFilmSources,
    bool? usePlaytorrio,
    String? debridProvider,
    String? debridKey,
    String? mdblistKey,
    String? traktToken,
    String? traktClientId,
    String? simklToken,
    String? simklClientId,
    String? updateChannel,
    bool? imdxEnabled,
    String? imdxBaseUrl,
    String? imdxApiKey,
  }) =>
      AppSettings(
        tmdbKey: tmdbKey ?? this.tmdbKey,
        accentId: accentId ?? this.accentId,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        preferMpv: preferMpv ?? this.preferMpv,
        addons: addons ?? this.addons,
        playlists: playlists ?? this.playlists,
        useFilmScrapers: useFilmScrapers ?? this.useFilmScrapers,
        disabledFilmSources: disabledFilmSources ?? this.disabledFilmSources,
        usePlaytorrio: usePlaytorrio ?? this.usePlaytorrio,
        debridProvider: debridProvider ?? this.debridProvider,
        debridKey: debridKey ?? this.debridKey,
        mdblistKey: mdblistKey ?? this.mdblistKey,
        traktToken: traktToken ?? this.traktToken,
        traktClientId: traktClientId ?? this.traktClientId,
        simklToken: simklToken ?? this.simklToken,
        simklClientId: simklClientId ?? this.simklClientId,
        updateChannel: updateChannel ?? this.updateChannel,
        imdxEnabled: imdxEnabled ?? this.imdxEnabled,
        imdxBaseUrl: imdxBaseUrl ?? this.imdxBaseUrl,
        imdxApiKey: imdxApiKey ?? this.imdxApiKey,
      );

  Map<String, dynamic> toJson() => {
        'tmdb_key': tmdbKey,
        'accent_id': accentId,
        'reduce_motion': reduceMotion,
        'prefer_mpv': preferMpv,
        'addons': addons.map((a) => a.toJson()).toList(),
        'playlists': playlists,
        'use_film_scrapers': useFilmScrapers,
        'disabled_film_sources': disabledFilmSources,
        'use_playtorrio': usePlaytorrio,
        'debrid_provider': debridProvider,
        'debrid_key': debridKey,
        'mdblist_key': mdblistKey,
        'trakt_token': traktToken,
        'trakt_client_id': traktClientId,
        'simkl_token': simklToken,
        'simkl_client_id': simklClientId,
        'update_channel': updateChannel,
        'imdx_enabled': imdxEnabled,
        'imdx_base_url': imdxBaseUrl,
        'imdx_api_key': imdxApiKey,
      };

  static AppSettings fromJson(Map<String, dynamic> json) => AppSettings(
        tmdbKey: (json['tmdb_key'] as String?) ?? '',
        accentId: (json['accent_id'] as String?) ?? 'aurora',
        reduceMotion: (json['reduce_motion'] as bool?) ?? false,
        preferMpv: (json['prefer_mpv'] as bool?) ?? false,
        addons: (json['addons'] as List?)
                ?.whereType<Map>()
                .map((entry) => Addon.tryFromJson(Map<String, dynamic>.from(entry)))
                .whereType<Addon>()
                .toList() ??
            const [],
        playlists: (json['playlists'] as List?)?.whereType<String>().toList() ?? const [],
        useFilmScrapers: (json['use_film_scrapers'] as bool?) ?? true,
        disabledFilmSources:
            (json['disabled_film_sources'] as List?)?.whereType<String>().toList() ?? const [],
        usePlaytorrio: (json['use_playtorrio'] as bool?) ?? true,
        debridProvider: (json['debrid_provider'] as String?) ?? 'none',
        debridKey: (json['debrid_key'] as String?) ?? '',
        mdblistKey: (json['mdblist_key'] as String?) ?? '',
        traktToken: (json['trakt_token'] as String?) ?? '',
        traktClientId: (json['trakt_client_id'] as String?) ?? '',
        simklToken: (json['simkl_token'] as String?) ?? '',
        simklClientId: (json['simkl_client_id'] as String?) ?? '',
        updateChannel: (json['update_channel'] as String?) ?? 'beta',
        imdxEnabled: (json['imdx_enabled'] as bool?) ?? false,
        imdxBaseUrl: (json['imdx_base_url'] as String?) ?? '',
        imdxApiKey: (json['imdx_api_key'] as String?) ?? '',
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

/// The app's single source of truth: profiles, settings, watchlist, playback
/// progress and search history, persisted in SharedPreferences as small JSON
/// blobs. Every profile owns its own slice of keys; the default profile keeps
/// the original `praha3.*` keys so existing data carries over untouched.
class AppState extends ChangeNotifier {
  AppState._(this._prefs, this._profiles, this._activeId)
      : _settings = const AppSettings(),
        _watchlist = [],
        _progress = {},
        _searchHistory = [],
        _favoriteStations = [],
        _recentStations = [],
        _customStations = [],
        _recentManga = [],
        _favoriteChannels = [],
        _smartRules = [],
        _xtreamPortals = [],
        _telegramChannels = [];

  static const String defaultProfileId = 'default';
  static const _profilesKey = 'praha3.profiles';
  static const _activeProfileKey = 'praha3.active_profile';

  final SharedPreferences _prefs;
  List<ProfileInfo> _profiles;
  String _activeId;
  bool _locked = false;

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
    final profiles = <ProfileInfo>[];
    try {
      final raw = prefs.getString(_profilesKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final profile = ProfileInfo.tryFromJson(Map<String, dynamic>.from(entry));
            if (profile != null) profiles.add(profile);
          }
        }
      }
    } catch (_) {
      profiles.clear();
    }
    if (!profiles.any((profile) => profile.id == defaultProfileId)) {
      profiles.insert(0, const ProfileInfo(id: defaultProfileId, name: 'Main', emoji: '🦉'));
    }

    var activeId = prefs.getString(_activeProfileKey) ?? defaultProfileId;
    if (!profiles.any((profile) => profile.id == activeId)) activeId = defaultProfileId;

    final state = AppState._(prefs, profiles, activeId);
    state._locked = state.profile.hasPin;
    state._loadProfileData();
    return state;
  }

  /// The key prefix for the active profile. The default profile keeps the
  /// original keys; every other profile is namespaced under its own id.
  String get _prefix => _activeId == defaultProfileId ? 'praha3.' : 'praha3.p.$_activeId.';

  String _key(String name) => '$_prefix$name';

  // ---- Profiles -------------------------------------------------------------

  List<ProfileInfo> get profiles => List.unmodifiable(_profiles);

  ProfileInfo get profile => _profiles.firstWhere(
        (entry) => entry.id == _activeId,
        orElse: () => _profiles.first,
      );

  bool get locked => _locked;

  bool get hasPin => profile.hasPin;

  void _saveProfiles() {
    _prefs.setString(_profilesKey, jsonEncode([for (final entry in _profiles) entry.toJson()]));
  }

  void _loadProfileData() {
    _tmdbClient?.dispose();
    _tmdbClient = null;
    _tmdbKeyCached = '';

    try {
      final raw = _prefs.getString(_key('settings'));
      _settings = raw == null
          ? const AppSettings()
          : AppSettings.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      _settings = const AppSettings();
    }

    _watchlist.clear();
    try {
      final raw = _prefs.getString(_key('watchlist'));
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final item = MediaItem.fromJson(Map<String, dynamic>.from(entry));
            if (item.title.isNotEmpty) _watchlist.add(item);
          }
        }
      }
    } catch (_) {
      _watchlist.clear();
    }

    _progress.clear();
    try {
      final raw = _prefs.getString(_key('progress'));
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((key, value) {
          if (key is String && value is Map) {
            final entry = WatchProgress.tryFromJson(Map<String, dynamic>.from(value));
            if (entry != null) _progress[key] = entry;
          }
        });
      }
    } catch (_) {
      _progress.clear();
    }

    _searchHistory.clear();
    try {
      final raw = _prefs.getString(_key('search'));
      if (raw != null) _searchHistory.addAll((jsonDecode(raw) as List).whereType<String>());
    } catch (_) {
      _searchHistory.clear();
    }

    List<RadioStation> readStations(String key) {
      final stations = <RadioStation>[];
      try {
        final raw = _prefs.getString(key);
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

    _favoriteStations
      ..clear()
      ..addAll(readStations(_key('radio.favorites')));
    _recentStations
      ..clear()
      ..addAll(readStations(_key('radio.recents')));
    _customStations
      ..clear()
      ..addAll(readStations(_key('radio.custom')));

    _recentManga.clear();
    try {
      final raw = _prefs.getString(_key('manga.recent'));
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final item = RecentManga.tryFromJson(Map<String, dynamic>.from(entry));
            if (item != null) _recentManga.add(item);
          }
        }
      }
    } catch (_) {
      _recentManga.clear();
    }

    _favoriteChannels.clear();
    try {
      final raw = _prefs.getString(_key('live.favorites'));
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final channel = IptvChannel.tryFromJson(Map<String, dynamic>.from(entry));
            if (channel != null) _favoriteChannels.add(channel);
          }
        }
      }
    } catch (_) {
      _favoriteChannels.clear();
    }

    _smartRules.clear();
    try {
      final raw = _prefs.getString(_key('live.smart'));
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final rule = SmartChannelRule.tryFromJson(Map<String, dynamic>.from(entry));
            if (rule != null) _smartRules.add(rule);
          }
        }
      }
    } catch (_) {
      _smartRules.clear();
    }

    _xtreamPortals.clear();
    try {
      final raw = _prefs.getString(_key('live.xtream'));
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final portal = XtreamPortal.tryFromJson(Map<String, dynamic>.from(entry));
            if (portal != null) _xtreamPortals.add(portal);
          }
        }
      }
    } catch (_) {
      _xtreamPortals.clear();
    }

    _telegramChannels.clear();
    try {
      final raw = _prefs.getString(_key('telegram.channels'));
      if (raw != null) _telegramChannels.addAll((jsonDecode(raw) as List).whereType<String>());
    } catch (_) {
      _telegramChannels.clear();
    }

    PrahaMotion.reduceMotion = _settings.reduceMotion;
  }

  /// Checks a PIN against a profile's stored value and upgrades a legacy hash
  /// to the stretched format on success.
  bool verifyProfilePin(String id, String pin) {
    final index = _profiles.indexWhere((entry) => entry.id == id);
    if (index < 0) return false;
    final target = _profiles[index];
    if (!target.hasPin) return true;
    if (!verifyPin(pin, target.pinHash)) return false;
    if (!isPbkdf2Hash(target.pinHash)) {
      _profiles[index] = target.copyWith(pinHash: hashPin(pin));
      _saveProfiles();
    }
    return true;
  }

  bool unlockWithPin(String pin) {
    if (!profile.hasPin) {
      _locked = false;
      notifyListeners();
      return true;
    }
    if (!verifyProfilePin(_activeId, pin)) return false;
    _locked = false;
    notifyListeners();
    return true;
  }

  void lock() {
    if (!profile.hasPin) return;
    _locked = true;
    notifyListeners();
  }

  void switchProfile(String id, {bool unlocked = false}) {
    if (!_profiles.any((entry) => entry.id == id)) return;
    if (id == _activeId) {
      if (unlocked && _locked) {
        _locked = false;
        notifyListeners();
      }
      return;
    }
    _activeId = id;
    _prefs.setString(_activeProfileKey, id);
    _locked = _profiles.firstWhere((entry) => entry.id == id).hasPin && !unlocked;
    _loadProfileData();
    notifyListeners();
  }

  String createProfile(String name, {String emoji = '🦉'}) {
    final cleanName = name.trim().isEmpty ? 'Profile' : name.trim();
    final id = 'p${DateTime.now().millisecondsSinceEpoch}';
    _profiles.add(ProfileInfo(id: id, name: cleanName, emoji: emoji.trim().isEmpty ? '🦉' : emoji.trim()));
    _saveProfiles();
    switchProfile(id, unlocked: true);
    return id;
  }

  void updateProfile(String id, {String? name, String? emoji}) {
    final index = _profiles.indexWhere((entry) => entry.id == id);
    if (index < 0) return;
    final current = _profiles[index];
    final cleanName = (name ?? current.name).trim();
    final cleanEmoji = (emoji ?? current.emoji).trim();
    _profiles[index] = current.copyWith(
      name: cleanName.isEmpty ? current.name : cleanName,
      emoji: cleanEmoji.isEmpty ? current.emoji : cleanEmoji,
    );
    _saveProfiles();
    notifyListeners();
  }

  /// Sets (or clears, with an empty value) a profile's PIN.
  void setProfilePin(String id, String pin) {
    final index = _profiles.indexWhere((entry) => entry.id == id);
    if (index < 0) return;
    final clean = pin.trim();
    _profiles[index] = _profiles[index].copyWith(pinHash: clean.isEmpty ? '' : hashPin(clean));
    _saveProfiles();
    if (clean.isEmpty && id == _activeId) _locked = false;
    notifyListeners();
  }

  void deleteProfile(String id) {
    if (id == defaultProfileId) return;
    if (!_profiles.any((entry) => entry.id == id)) return;
    _profiles.removeWhere((entry) => entry.id == id);
    _saveProfiles();
    final prefix = 'praha3.p.$id.';
    for (final key in _prefs.getKeys().where((key) => key.startsWith(prefix)).toList()) {
      _prefs.remove(key);
    }
    if (id == _activeId) {
      switchProfile(defaultProfileId, unlocked: true);
    } else {
      notifyListeners();
    }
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
    _prefs.setString(_key('live.favorites'), jsonEncode([for (final c in _favoriteChannels) c.toJson()]));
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
    _prefs.setString(_key('live.smart'), jsonEncode([for (final r in _smartRules) r.toJson()]));
    notifyListeners();
  }

  void removeSmartRule(String id) {
    final before = _smartRules.length;
    _smartRules.removeWhere((rule) => rule.id == id);
    if (_smartRules.length == before) return;
    _prefs.setString(_key('live.smart'), jsonEncode([for (final r in _smartRules) r.toJson()]));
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
    _prefs.setString(_key('live.xtream'), jsonEncode([for (final p in _xtreamPortals) p.toJson()]));
    notifyListeners();
  }

  void removeXtreamPortal(String id) {
    final before = _xtreamPortals.length;
    _xtreamPortals.removeWhere((portal) => portal.id == id);
    if (_xtreamPortals.length == before) return;
    _prefs.setString(_key('live.xtream'), jsonEncode([for (final p in _xtreamPortals) p.toJson()]));
    notifyListeners();
  }

  void addTelegramChannel(String channel) {
    final clean = channel.trim().replaceFirst(RegExp(r'^@'), '');
    if (clean.isEmpty || _telegramChannels.any((c) => c.toLowerCase() == clean.toLowerCase())) return;
    _telegramChannels.insert(0, clean);
    _prefs.setString(_key('telegram.channels'), jsonEncode(_telegramChannels));
    notifyListeners();
  }

  void removeTelegramChannel(String channel) {
    final before = _telegramChannels.length;
    _telegramChannels.removeWhere((c) => c.toLowerCase() == channel.toLowerCase());
    if (_telegramChannels.length == before) return;
    _prefs.setString(_key('telegram.channels'), jsonEncode(_telegramChannels));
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
    _prefs.setString(_key('radio.favorites'), jsonEncode([for (final s in _favoriteStations) s.toJson()]));
    notifyListeners();
  }

  void addRecentStation(RadioStation station) {
    if (station.source == 'custom') return;
    _recentStations.removeWhere((entry) => entry.id == station.id);
    _recentStations.insert(0, station);
    if (_recentStations.length > 12) _recentStations.removeRange(12, _recentStations.length);
    _prefs.setString(_key('radio.recents'), jsonEncode([for (final s in _recentStations) s.toJson()]));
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
    _prefs.setString(_key('radio.custom'), jsonEncode([for (final s in _customStations) s.toJson()]));
    notifyListeners();
  }

  void removeCustomStation(String id) {
    final before = _customStations.length;
    _customStations.removeWhere((station) => station.id == id);
    if (_customStations.length == before) return;
    _prefs.setString(_key('radio.custom'), jsonEncode([for (final s in _customStations) s.toJson()]));
    notifyListeners();
  }

  void recordMangaRead(RecentManga entry) {
    _recentManga.removeWhere((item) => item.mangaId == entry.mangaId);
    _recentManga.insert(0, entry);
    if (_recentManga.length > 8) _recentManga.removeRange(8, _recentManga.length);
    _prefs.setString(_key('manga.recent'), jsonEncode([for (final item in _recentManga) item.toJson()]));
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
    _prefs.setString(_key('settings'), jsonEncode(_settings.toJson()));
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

  void setPreferMpv(bool value) {
    if (_settings.preferMpv == value) return;
    _settings = _settings.copyWith(preferMpv: value);
    _saveSettings();
  }

  void setUseFilmScrapers(bool value) {
    if (_settings.useFilmScrapers == value) return;
    _settings = _settings.copyWith(useFilmScrapers: value);
    _saveSettings();
  }

  void setUsePlaytorrio(bool value) {
    if (_settings.usePlaytorrio == value) return;
    _settings = _settings.copyWith(usePlaytorrio: value);
    _saveSettings();
  }

  /// Enables or disables one of the bundled film scraper sources.
  void setFilmSourceEnabled(String id, bool enabled) {
    final disabled = _settings.disabledFilmSources.toSet();
    if (enabled) {
      disabled.remove(id);
    } else {
      disabled.add(id);
    }
    _settings = _settings.copyWith(disabledFilmSources: disabled.toList()..sort());
    _saveSettings();
  }

  void setDebrid(String provider, String apiKey) {
    _settings = _settings.copyWith(debridProvider: provider, debridKey: apiKey.trim());
    _saveSettings();
  }

  void setMdblistKey(String key) {
    _settings = _settings.copyWith(mdblistKey: key.trim());
    _saveSettings();
  }

  void setSyncSettings({
    String? traktToken,
    String? traktClientId,
    String? simklToken,
    String? simklClientId,
  }) {
    _settings = _settings.copyWith(
      traktToken: traktToken?.trim(),
      traktClientId: traktClientId?.trim(),
      simklToken: simklToken?.trim(),
      simklClientId: simklClientId?.trim(),
    );
    _saveSettings();
  }

  void setImdx({bool? enabled, String? baseUrl, String? apiKey}) {
    _settings = _settings.copyWith(
      imdxEnabled: enabled,
      imdxBaseUrl: baseUrl?.trim(),
      imdxApiKey: apiKey?.trim(),
    );
    _saveSettings();
  }

  void setUpdateChannel(String channel) {
    final clean = channel == 'stable' ? 'stable' : 'beta';
    if (_settings.updateChannel == clean) return;
    _settings = _settings.copyWith(updateChannel: clean);
    _saveSettings();
  }

  /// Re-reads everything from [SharedPreferences] after a backup import.
  void reloadFromPrefs() {
    final profiles = <ProfileInfo>[];
    try {
      final raw = _prefs.getString(_profilesKey);
      if (raw != null) {
        for (final entry in jsonDecode(raw) as List) {
          if (entry is Map) {
            final profile = ProfileInfo.tryFromJson(Map<String, dynamic>.from(entry));
            if (profile != null) profiles.add(profile);
          }
        }
      }
    } catch (_) {
      profiles.clear();
    }
    if (!profiles.any((profile) => profile.id == defaultProfileId)) {
      profiles.insert(0, const ProfileInfo(id: defaultProfileId, name: 'Main', emoji: '🦉'));
    }
    _profiles
      ..clear()
      ..addAll(profiles);
    var activeId = _prefs.getString(_activeProfileKey) ?? defaultProfileId;
    if (!profiles.any((profile) => profile.id == activeId)) activeId = defaultProfileId;
    _activeId = activeId;
    _locked = profile.hasPin;
    _loadProfileData();
    notifyListeners();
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
    _prefs.setString(_key('watchlist'), jsonEncode(_watchlist.map((e) => e.toJson()).toList()));
    final mdblistKey = _settings.mdblistKey.trim();
    if (mdblistKey.isNotEmpty) {
      // Mirror the toggle to MDBList best-effort; the local list is the source
      // of truth and a failed mirror never blocks it.
      MdbListService().syncWatchlist(
        mdblistKey,
        imdbId: item.imdbId,
        tmdbId: item.id,
        isMovie: item.type == MediaType.movie,
        add: added,
      ).ignore();
    }
    notifyListeners();
    return added;
  }

  void removeFromWatchlist(MediaItem item) {
    final before = _watchlist.length;
    _watchlist.removeWhere((entry) => entry.key == item.key);
    if (_watchlist.length == before) return;
    _prefs.setString(_key('watchlist'), jsonEncode(_watchlist.map((e) => e.toJson()).toList()));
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
    _prefs.setString(_key('progress'), jsonEncode(payload));
    notifyListeners();
  }

  void clearProgress(MediaItem item) {
    if (_progress.remove(item.key) == null) return;
    final payload = {for (final entry in _progress.entries) entry.key: entry.value.toJson()};
    _prefs.setString(_key('progress'), jsonEncode(payload));
    notifyListeners();
  }

  // ---- Search history --------------------------------------------------------

  void addSearchTerm(String term) {
    final clean = term.trim();
    if (clean.length < 2) return;
    _searchHistory.remove(clean);
    _searchHistory.insert(0, clean);
    if (_searchHistory.length > 10) _searchHistory.removeRange(10, _searchHistory.length);
    _prefs.setString(_key('search'), jsonEncode(_searchHistory));
    notifyListeners();
  }

  void clearSearchHistory() {
    if (_searchHistory.isEmpty) return;
    _searchHistory.clear();
    _prefs.setString(_key('search'), jsonEncode(_searchHistory));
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
