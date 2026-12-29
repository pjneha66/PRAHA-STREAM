import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/addon.dart';
import 'engine_host.dart';

class RuleCatalog {
  final String id;
  final String name;
  final String type;
  const RuleCatalog({required this.id, required this.name, this.type = 'movie'});
}

class RuleTitle {
  final Map<String, dynamic> media;
  final Map<String, dynamic>? payload;
  const RuleTitle({required this.media, this.payload});

  String get id => '${media['id'] ?? ''}';
  String get title => '${media['title'] ?? ''}';
  String? get posterUrl => media['posterUrl'] as String?;
}

class RuleConfig {
  final String id;
  final String name;
  final Map<String, dynamic> config;
  const RuleConfig({required this.id, required this.name, required this.config});

  String get subtitle => '${config['baseUrl'] ?? ''}'.isNotEmpty ? '${config['baseUrl']}' : 'JSON API';

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'config': config};

  static RuleConfig? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final config = raw['config'];
    if (id is! String || name is! String || config is! Map) return null;
    return RuleConfig(id: id, name: name, config: Map<String, dynamic>.from(config));
  }
}

/// The JSON-rule scrapers: a config is the same JSON Hikari's UniversalScraper
/// accepts (HTML selector rules, or an "api" block); it is pasted once, stored
/// on device, and then browsed like any other source.
class RuleScraperService {
  RuleScraperService._();

  static const String _configsKey = 'praha3.ruleScraper.sources';

  static Future<List<RuleConfig>> loadConfigs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_configsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map(RuleConfig.tryFromJson).whereType<RuleConfig>().toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> saveConfigs(List<RuleConfig> configs) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configsKey, jsonEncode([for (final config in configs) config.toJson()]));
    } catch (_) {
      // Storage full: the list stands for this session.
    }
  }

  /// The same id derivation the React panel uses (a 32-bit string hash).
  static String configId(Map<String, dynamic> config) {
    final seed = '${config['name'] ?? ''}|${config['baseUrl'] ?? ''}';
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = ((hash << 5) - hash + unit) & 0xffffffff;
      if (hash >= 0x80000000) hash -= 0x100000000;
    }
    final abs = hash.abs();
    return 'rule_${abs.toRadixString(36)}';
  }

  /// Parses and validates a pasted config the way the panel does.
  static Map<String, dynamic> parseConfig(String draft) {
    Object? parsed;
    try {
      parsed = jsonDecode(draft);
    } catch (_) {
      throw const FormatException('The config is not valid JSON.');
    }
    if (parsed is! Map) throw const FormatException('The config needs a "name" field.');
    final config = Map<String, dynamic>.from(parsed);
    if ('${config['name'] ?? ''}'.trim().isEmpty) {
      throw const FormatException('The config needs a "name" field.');
    }
    final hasBase = '${config['baseUrl'] ?? ''}'.trim().isNotEmpty;
    final hasApi = config['api'] is Map;
    if (!hasBase && !hasApi) {
      throw const FormatException('The config needs a "baseUrl" or an "api" block.');
    }
    return config;
  }

  static Future<List<RuleCatalog>> catalogs(Map<String, dynamic> config) async {
    final raw = await EngineHost.instance.run<Object?>('ruleCatalogs', [config]);
    final out = <RuleCatalog>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final id = '${entry['id'] ?? ''}';
        if (id.isEmpty) continue;
        out.add(RuleCatalog(id: id, name: '${entry['name'] ?? id}', type: '${entry['type'] ?? 'movie'}'));
      }
    }
    return out;
  }

  static List<Map<String, dynamic>> _media(Object? raw) {
    final out = <Map<String, dynamic>>[];
    if (raw is! List) return out;
    for (final entry in raw) {
      if (entry is Map) out.add(Map<String, dynamic>.from(entry));
    }
    return out;
  }

  static Future<List<Map<String, dynamic>>> browse(Map<String, dynamic> config, String catalogId, {int page = 1}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ruleBrowse',
      [config, catalogId, page],
      timeout: const Duration(seconds: 60),
    );
    return _media(raw);
  }

  static Future<List<Map<String, dynamic>>> search(Map<String, dynamic> config, String query, {int page = 1}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ruleSearch',
      [config, query, page],
      timeout: const Duration(seconds: 60),
    );
    return _media(raw);
  }

  /// Opens a rule title: details and episodes, with the payload streams need.
  static Future<RuleTitle> open(Map<String, dynamic> config, Map<String, dynamic> media) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ruleOpen',
      [config, media],
      timeout: const Duration(seconds: 60),
    );
    if (raw is! Map) return RuleTitle(media: media);
    final map = Map<String, dynamic>.from(raw);
    return RuleTitle(
      media: map,
      payload: map['ruleScraper'] is Map ? Map<String, dynamic>.from(map['ruleScraper'] as Map) : null,
    );
  }

  static Future<List<StreamSource>> streams(Map<String, dynamic> payload, {int? season, int? episode}) async {
    final raw = await EngineHost.instance.run<Object?>(
      'ruleStreams',
      [payload, season, episode],
      timeout: const Duration(seconds: 70),
    );
    final out = <StreamSource>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final mapped = StreamSource.tryFromEngineJson(Map<String, dynamic>.from(entry));
        if (mapped != null) out.add(mapped);
      }
    }
    return out;
  }
}
