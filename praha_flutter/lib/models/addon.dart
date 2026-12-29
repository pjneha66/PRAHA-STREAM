import 'package:flutter/foundation.dart';

/// One catalog a Stremio addon declares in its manifest.
@immutable
class AddonCatalog {
  final String type;
  final String id;
  final String name;

  const AddonCatalog({required this.type, required this.id, required this.name});

  Map<String, dynamic> toJson() => {'type': type, 'id': id, 'name': name};

  static AddonCatalog? tryFromJson(Map<String, dynamic> json) {
    final type = (json['type'] as String?)?.trim() ?? '';
    final id = (json['id'] as String?)?.trim() ?? '';
    if (type.isEmpty || id.isEmpty) return null;
    return AddonCatalog(type: type, id: id, name: (json['name'] as String?)?.trim() ?? id);
  }
}

/// A Stremio-compatible addon installed by the user. Only the manifest fields
/// the app actually uses are kept; the raw URL stays the source of truth.
@immutable
class Addon {
  final String manifestUrl;
  final String baseUrl;
  final String id;
  final String name;
  final String version;
  final String description;
  final List<String> types;
  final List<String> resources;
  final List<String> catalogs;

  /// The same catalogs with their ids and types, so the Shorts tab (and any
  /// other catalog view) can request them.
  final List<AddonCatalog> catalogDefs;
  final String? logo;
  final bool enabled;

  const Addon({
    required this.manifestUrl,
    required this.baseUrl,
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.types,
    required this.resources,
    required this.catalogs,
    this.catalogDefs = const [],
    this.logo,
    this.enabled = true,
  });

  bool get supportsStreams => resources.contains('stream');
  bool get supportsCatalog => resources.contains('catalog');

  String get initial => name.isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();

  Addon copyWith({bool? enabled, List<AddonCatalog>? catalogDefs}) => Addon(
        manifestUrl: manifestUrl,
        baseUrl: baseUrl,
        id: id,
        name: name,
        version: version,
        description: description,
        types: types,
        resources: resources,
        catalogs: catalogs,
        catalogDefs: catalogDefs ?? this.catalogDefs,
        logo: logo,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'manifest_url': manifestUrl,
        'base_url': baseUrl,
        'id': id,
        'name': name,
        'version': version,
        'description': description,
        'types': types,
        'resources': resources,
        'catalogs': catalogs,
        'catalog_defs': catalogDefs.map((c) => c.toJson()).toList(),
        'logo': logo,
        'enabled': enabled,
      };

  static Addon? tryFromJson(Map<String, dynamic> json) {
    final manifestUrl = json['manifest_url'] as String?;
    final id = json['id'] as String?;
    final name = json['name'] as String?;
    if (manifestUrl == null || id == null || name == null) return null;
    return Addon(
      manifestUrl: manifestUrl,
      baseUrl: (json['base_url'] as String?) ?? manifestUrl.replaceAll(RegExp(r'/manifest\.json$'), ''),
      id: id,
      name: name,
      version: (json['version'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      types: (json['types'] as List?)?.whereType<String>().toList() ?? const [],
      resources: (json['resources'] as List?)?.whereType<String>().toList() ?? const [],
      catalogs: (json['catalogs'] as List?)?.whereType<String>().toList() ?? const [],
      catalogDefs: (json['catalog_defs'] as List?)
              ?.whereType<Map>()
              .map((entry) => AddonCatalog.tryFromJson(Map<String, dynamic>.from(entry)))
              .whereType<AddonCatalog>()
              .toList() ??
          const [],
      logo: json['logo'] as String?,
      enabled: (json['enabled'] as bool?) ?? true,
    );
  }
}

/// One playable source returned by a stream addon.
@immutable
class StreamSource {
  final String addonName;
  final String addonId;
  final String? name;
  final String? title;
  final String? description;
  final String? url;
  final String? infoHash;
  final Map<String, String> headers;

  /// Scraper metadata (VyseTV film sources, PlayTorrio, embeds): resolution,
  /// format, seeders, file size, spoken language and the priority stage.
  final String? quality;
  final String? format;
  final int? seeders;
  final String? size;
  final String? language;

  /// `scraper`, `debrid`, `torrserver`, `nuvio`, `stremio`, `playtorrio`,
  /// `iptv` or `embed` — decides the source list's ranking stage.
  final String? sourceType;

  const StreamSource({
    required this.addonName,
    required this.addonId,
    this.name,
    this.title,
    this.description,
    this.url,
    this.infoHash,
    this.headers = const {},
    this.quality,
    this.format,
    this.seeders,
    this.size,
    this.language,
    this.sourceType,
  });

  /// Maps one scraper/PlayTorrio stream JSON object to a stream source.
  static StreamSource? tryFromEngineJson(Map<String, dynamic> json) {
    final url = (json['url'] ?? '').toString().trim();
    final infoHash = (json['infoHash'] ?? '').toString().trim();
    if (url.isEmpty && infoHash.isEmpty) return null;
    final sourceName = (json['sourceName'] ?? json['provider'] ?? 'Stream').toString();
    final title = (json['title'] ?? '').toString();
    final headers = <String, String>{};
    final rawHeaders = json['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((key, value) {
        if (key != null && value != null) headers['$key'] = '$value';
      });
    }
    return StreamSource(
      addonName: sourceName,
      addonId: (json['id'] ?? sourceName).toString(),
      name: title,
      title: title,
      description: (json['description'] as String?) ?? (json['size'] as String?),
      url: url.isEmpty ? null : url,
      infoHash: infoHash.isEmpty ? null : infoHash,
      headers: headers,
      quality: json['quality'] as String?,
      format: json['format'] as String?,
      seeders: (json['seeders'] as num?)?.toInt(),
      size: json['size'] as String?,
      language: json['language'] as String?,
      sourceType: (json['sourceType'] as String?) ?? 'scraper',
    );
  }

  bool get playable => url != null && url!.trim().isNotEmpty;

  String get displayTitle {
    final t = title?.trim() ?? '';
    if (t.isNotEmpty) return t;
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) return n;
    return 'Stream';
  }

  /// Everything a ranking heuristic may inspect, joined once.
  String get analysisText => [
        name ?? '',
        title ?? '',
        description ?? '',
        quality ?? '',
        size ?? '',
        language ?? '',
        if (seeders != null) '👤 $seeders',
      ].join(' ').toLowerCase();
}

/// A channel parsed from an M3U playlist or an Xtream portal.
@immutable
class IptvChannel {
  final String name;
  final String url;
  final String logo;
  final String group;

  const IptvChannel({
    required this.name,
    required this.url,
    this.logo = '',
    this.group = 'Ungrouped',
  });

  Map<String, dynamic> toJson() => {'name': name, 'url': url, 'logo': logo, 'group': group};

  static IptvChannel? tryFromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? '').toString().trim();
    final url = (json['url'] ?? '').toString().trim();
    if (name.isEmpty || url.isEmpty) return null;
    return IptvChannel(
      name: name,
      url: url,
      logo: (json['logo'] ?? '').toString(),
      group: (json['group'] ?? 'Ungrouped').toString(),
    );
  }
}
