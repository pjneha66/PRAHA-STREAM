import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

/// Port of services/backupSyncService.ts for the Flutter app's own store:
/// every `praha3.*` key (profiles, settings, watchlists, progress, history,
/// radio stations, live TV portals, reading history) travels in one JSON file.
class BackupService {
  BackupService._();

  static const String appTag = 'praha-stream';
  static const int backupVersion = 3;
  static const String _prefix = 'praha3.';
  static const String _activeProfileKey = 'praha3.active_profile';

  static const Set<String> _dangerousKeys = {'__proto__', 'constructor', 'prototype'};

  /// Builds the backup JSON from the current preferences.
  static String export(SharedPreferences prefs) {
    final storage = <String, dynamic>{};
    final keys = prefs.getKeys().where((key) => key.startsWith(_prefix)).toList()..sort();
    for (final key in keys) {
      final value = prefs.get(key);
      if (value is String || value is num || value is bool) {
        storage[key] = value;
      } else if (value is List) {
        storage[key] = value.whereType<String>().toList();
      }
    }
    return const JsonEncoder.withIndent('  ').convert({
      'app': appTag,
      'version': backupVersion,
      'exportedAt': DateTime.now().millisecondsSinceEpoch,
      'profiles': prefs.getString('praha3.profiles') ?? '',
      'activeProfileId': prefs.getString(_activeProfileKey) ?? 'default',
      'storage': storage,
    });
  }

  /// Validates a backup and writes it into [prefs]. Returns the profile count.
  static int restore(SharedPreferences prefs, String rawJson) {
    dynamic parsed;
    try {
      parsed = jsonDecode(rawJson);
    } catch (_) {
      throw const BackupException('The selected file is not valid JSON.');
    }
    if (parsed is! Map) throw const BackupException('Backup file is empty or malformed.');
    if (parsed['app'] != appTag) {
      throw const BackupException('This file is not a valid PRAHA STREAM backup.');
    }
    final storage = parsed['storage'];
    if (storage is! Map) throw const BackupException('The backup contains no app data.');
    if (storage.length > 5000) throw const BackupException('The backup contains too many entries.');

    // Clean the keys we own before restoring, so nothing stale survives.
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix)).toList()) {
      prefs.remove(key);
    }

    var restored = 0;
    storage.forEach((key, value) {
      final name = '$key';
      if (!name.startsWith(_prefix) || _dangerousKeys.contains(name) || name.length > 200) return;
      if (value is String) {
        prefs.setString(name, value.length > 2000000 ? value.substring(0, 2000000) : value);
        restored++;
      } else if (value is num) {
        prefs.setDouble(name, value.toDouble());
        restored++;
      } else if (value is bool) {
        prefs.setBool(name, value);
        restored++;
      } else if (value is List) {
        final list = value.whereType<String>().take(2000).map((entry) => entry.length > 20000 ? entry.substring(0, 20000) : entry).toList();
        prefs.setStringList(name, list);
        restored++;
      }
    });
    if (restored == 0) throw const BackupException('The backup contains no PRAHA STREAM data.');

    int profileCount = 1;
    try {
      final profiles = jsonDecode(prefs.getString('praha3.profiles') ?? '[]');
      if (profiles is List && profiles.isNotEmpty) profileCount = profiles.length;
    } catch (_) {
      // Malformed profile list falls back to the default profile.
    }
    return profileCount;
  }
}
