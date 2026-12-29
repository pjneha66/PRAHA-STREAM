import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// One internet radio station, from SomaFM, Radio Browser or the user.
class RadioStation {
  final String id;
  final String name;
  final String streamUrl;
  final String? playlistUrl;
  final String? logoUrl;
  final String genre;
  final List<String> tags;
  final String country;
  final String countryCode;
  final String codec;
  final int bitrate;
  final int votes;
  final String? homepage;
  final String? nowPlaying;
  final String? description;
  final String source; // somafm | radiobrowser | custom
  final String? stationUuid;

  const RadioStation({
    required this.id,
    required this.name,
    required this.streamUrl,
    this.playlistUrl,
    this.logoUrl,
    this.genre = 'Internet Radio',
    this.tags = const [],
    this.country = '',
    this.countryCode = '',
    this.codec = '',
    this.bitrate = 0,
    this.votes = 0,
    this.homepage,
    this.nowPlaying,
    this.description,
    this.source = 'radiobrowser',
    this.stationUuid,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'stream_url': streamUrl,
        'playlist_url': playlistUrl,
        'logo_url': logoUrl,
        'genre': genre,
        'tags': tags,
        'country': country,
        'country_code': countryCode,
        'codec': codec,
        'bitrate': bitrate,
        'votes': votes,
        'homepage': homepage,
        'source': source,
        'station_uuid': stationUuid,
      };

  static RadioStation? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final name = json['name'] as String?;
    final streamUrl = json['stream_url'] as String?;
    if (id == null || name == null || streamUrl == null || name.isEmpty || streamUrl.isEmpty) return null;
    return RadioStation(
      id: id,
      name: name,
      streamUrl: streamUrl,
      playlistUrl: json['playlist_url'] as String?,
      logoUrl: json['logo_url'] as String?,
      genre: (json['genre'] as String?) ?? 'Internet Radio',
      tags: (json['tags'] as List?)?.whereType<String>().toList() ?? const [],
      country: (json['country'] as String?) ?? '',
      countryCode: (json['country_code'] as String?) ?? '',
      codec: (json['codec'] as String?) ?? '',
      bitrate: (json['bitrate'] as num?)?.toInt() ?? 0,
      votes: (json['votes'] as num?)?.toInt() ?? 0,
      homepage: json['homepage'] as String?,
      source: (json['source'] as String?) ?? 'custom',
      stationUuid: json['station_uuid'] as String?,
    );
  }
}

class RadioException implements Exception {
  final String message;
  const RadioException(this.message);

  @override
  String toString() => message;
}

class RadioCategoryDef {
  final String id;
  final String label;
  const RadioCategoryDef(this.id, this.label);
}

/// The browse rail, in the same order VyseTV shows it.
const List<RadioCategoryDef> radioCategories = [
  RadioCategoryDef('featured', 'Featured'),
  RadioCategoryDef('somafm', 'SomaFM'),
  RadioCategoryDef('anime', 'Anime & J-Pop'),
  RadioCategoryDef('lofi', 'Lo-Fi & Chill'),
  RadioCategoryDef('synthwave', 'Synthwave'),
  RadioCategoryDef('jazz', 'Jazz'),
  RadioCategoryDef('electronic', 'Electronic'),
  RadioCategoryDef('rock', 'Rock & Metal'),
  RadioCategoryDef('classical', 'Classical'),
  RadioCategoryDef('news', 'News & Talk'),
  RadioCategoryDef('top', 'World Top'),
  RadioCategoryDef('favorites', 'Favorites'),
  RadioCategoryDef('recents', 'Recent'),
  RadioCategoryDef('custom', 'My Streams'),
];

const String radioUserAgent = 'PRAHA-STREAM/3.1 (https://github.com/pjneha66/PRAHA-STREAM)';
const String somafmChannelsUrl = 'https://api.somafm.com/channels.json';

/// Radio Browser's public mirrors, asked in this order until one answers.
const List<String> radioBrowserHosts = [
  'de1.api.radio-browser.info',
  'fr1.api.radio-browser.info',
  'at1.api.radio-browser.info',
  'all.api.radio-browser.info',
];

String _rbVoted(String tag, int limit) =>
    '/json/stations/bytag/$tag?order=votes&reverse=true&hidebroken=true&limit=$limit';

class _Recipe {
  final List<String> soma;
  final List<String> rb;
  const _Recipe({this.soma = const [], this.rb = const []});
}

final Map<String, _Recipe> _recipes = {
  'anime': _Recipe(rb: [
    '/json/stations/bytagexact/anime?order=votes&reverse=true&hidebroken=true&limit=45',
    '/json/stations/bytagexact/jpop?order=votes&reverse=true&hidebroken=true&limit=25',
  ]),
  'lofi': _Recipe(
    soma: ['groovesalad', 'gsclassic', 'dronezone', 'lush', 'spacestation', 'vaporwaves', 'chillits'],
    rb: [
      '/json/stations/bytag/lofi?order=votes&reverse=true&hidebroken=true&limit=40',
      '/json/stations/bytagexact/chillout?order=votes&reverse=true&hidebroken=true&limit=30',
    ],
  ),
  'synthwave': _Recipe(
    soma: ['defcon', 'vaporwaves', 'thetrip', 'synphaera'],
    rb: ['/json/stations/bytag/synthwave?order=votes&reverse=true&hidebroken=true&limit=50'],
  ),
  'jazz': _Recipe(soma: ['sonicuniverse', 'secretagent', 'illstreet'], rb: [_rbVoted('jazz', 50)]),
  'electronic': _Recipe(soma: ['cliqhop', 'beatblender', 'dubstep', 'thetrip', 'fluid'], rb: [_rbVoted('electronic', 50)]),
  'rock': _Recipe(soma: ['metal', 'bagel', 'indiepop', 'u80s'], rb: [_rbVoted('rock', 50)]),
  'classical': _Recipe(rb: [_rbVoted('classical', 50)]),
  'news': _Recipe(rb: [_rbVoted('news', 50)]),
  'top': _Recipe(rb: ['/json/stations/topvote?limit=75&hidebroken=true']),
};

const List<String> _featuredSoma = ['groovesalad', 'dronezone', 'lush', 'indiepop', 'defcon'];

/// True for a station *playlist*; `.m3u8` is HLS and plays as it is.
bool isPlaylistUrl(String url) {
  final path = url.toLowerCase().split('?').first;
  return path.endsWith('.pls') || path.endsWith('.m3u');
}

/// Every stream URL in a `.pls` or `.m3u` body, in file order.
List<String> parsePlaylistUrls(String body) {
  final pls = <({int order, String url})>[];
  final m3u = <String>[];
  for (final raw in body.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final match = RegExp(r'^file(\d+)\s*=\s*(https?://\S+)', caseSensitive: false).firstMatch(line);
    if (match != null) {
      pls.add((order: int.tryParse(match.group(1)!) ?? 999, url: match.group(2)!.trim()));
      continue;
    }
    if (!line.startsWith('#') && RegExp(r'^https?://', caseSensitive: false).hasMatch(line)) {
      m3u.add(line);
    }
  }
  if (pls.isNotEmpty) {
    pls.sort((a, b) => a.order.compareTo(b.order));
    return [for (final entry in pls) entry.url];
  }
  return m3u;
}

/// HTTPS first, so Android's cleartext limit never blocks a station.
String? pickBestStreamUrl(List<String> urls) {
  if (urls.isEmpty) return null;
  for (final url in urls) {
    if (url.startsWith('https://')) return url;
  }
  return urls.first;
}

/// Drops the same station listed twice, and the same stream under two names.
List<RadioStation> dedupeStations(List<RadioStation> stations) {
  final seenIds = <String>{};
  final seenUrls = <String>{};
  final out = <RadioStation>[];
  for (final station in stations) {
    if (!seenIds.add(station.id)) continue;
    final url = station.streamUrl.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');
    if (url.isNotEmpty && !seenUrls.add(url)) continue;
    out.add(station);
  }
  return out;
}

/// SomaFM's `channels.json`, one station per channel, loudest first.
List<RadioStation> parseSomafmJson(String body) {
  dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return const [];
  }
  final channels = decoded is Map ? decoded['channels'] : null;
  if (channels is! List) return const [];
  final out = <RadioStation>[];
  for (final raw in channels) {
    if (raw is! Map) continue;
    final id = (raw['id'] ?? '').toString().trim();
    final title = (raw['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) continue;
    String? bestUrl;
    var bestScore = -1;
    var codec = 'mp3';
    var bitrate = 128;
    final playlists = raw['playlists'];
    if (playlists is List) {
      for (final entry in playlists) {
        if (entry is! Map) continue;
        final url = (entry['url'] ?? '').toString().trim();
        if (url.isEmpty) continue;
        final format = (entry['format'] ?? '').toString().toLowerCase();
        final quality = (entry['quality'] ?? '').toString().toLowerCase();
        final isSsl = url.startsWith('https://') && !url.contains('/nossl/');
        var score = isSsl ? 100 : 0;
        if (quality == 'highest') {
          score += 30;
        } else if (quality == 'high') {
          score += 20;
        } else if (quality == 'low') {
          score += 5;
        }
        if (format == 'mp3') {
          score += 15;
        } else if (format == 'aac') {
          score += 12;
        } else if (format == 'aacp') {
          score += 6;
        }
        if (score > bestScore) {
          bestScore = score;
          bestUrl = url;
          codec = format.isEmpty ? 'mp3' : format;
          bitrate = quality == 'highest' && format == 'mp3' ? 256 : (format == 'aac' && quality == 'highest' ? 130 : 128);
        }
      }
    }
    final genreRaw = (raw['genre'] ?? '').toString().trim();
    final art = (raw['xlimage'] ?? raw['largeimage'] ?? raw['image'] ?? '').toString().trim();
    out.add(RadioStation(
      id: 'somafm:$id',
      name: 'SomaFM: $title',
      streamUrl: 'https://ice1.somafm.com/$id-128-mp3',
      playlistUrl: bestUrl ?? 'https://somafm.com/$id.pls',
      logoUrl: art.startsWith('http') ? art : null,
      genre: genreRaw.isNotEmpty ? genreRaw.replaceAll('|', ' · ') : 'Ambient · Electronic',
      tags: genreRaw.split('|').map((t) => t.trim()).where((t) => t.isNotEmpty).toList(),
      country: 'United States',
      countryCode: 'US',
      codec: codec,
      bitrate: bitrate,
      votes: (raw['listeners'] is num) ? (raw['listeners'] as num).toInt() : 0,
      homepage: 'https://somafm.com/$id/',
      nowPlaying: ((raw['lastPlaying'] ?? '').toString().trim()).isEmpty ? null : (raw['lastPlaying'] ?? '').toString().trim(),
      description: ((raw['description'] ?? '').toString().trim()).isEmpty ? null : (raw['description'] ?? '').toString().trim(),
      source: 'somafm',
    ));
  }
  out.sort((a, b) => b.votes.compareTo(a.votes));
  return out;
}

/// Radio Browser's station list. Broken stations (`lastcheckok: 0`) are dropped.
List<RadioStation> parseRadioBrowserJson(String body) {
  dynamic decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  final out = <RadioStation>[];
  for (final raw in decoded) {
    if (raw is! Map) continue;
    final uuid = (raw['stationuuid'] ?? '').toString().trim();
    final name = (raw['name'] ?? '').toString().trim();
    final resolved = (raw['url_resolved'] ?? '').toString().trim();
    final rawUrl = (raw['url'] ?? '').toString().trim();
    final streamUrl = resolved.isNotEmpty ? resolved : rawUrl;
    if (name.isEmpty || streamUrl.isEmpty) continue;
    final check = raw['lastcheckok'];
    if (check is num && check.toInt() == 0) continue;
    final tags = (raw['tags'] ?? '').toString().split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
    final favicon = (raw['favicon'] ?? '').toString().trim();
    final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    out.add(RadioStation(
      id: uuid.isNotEmpty ? 'rb:$uuid' : 'rb:$slug',
      name: name,
      streamUrl: streamUrl,
      playlistUrl: isPlaylistUrl(streamUrl) ? streamUrl : (isPlaylistUrl(rawUrl) ? rawUrl : null),
      logoUrl: favicon.startsWith('http') ? favicon : null,
      genre: tags.isNotEmpty ? tags.take(2).join(' · ') : 'Internet Radio',
      tags: tags,
      country: (raw['country'] ?? '').toString().trim(),
      countryCode: (raw['countrycode'] ?? '').toString().trim(),
      codec: (raw['codec'] ?? '').toString().trim(),
      bitrate: raw['bitrate'] is num ? (raw['bitrate'] as num).toInt() : 0,
      votes: raw['votes'] is num ? (raw['votes'] as num).toInt() : 0,
      homepage: ((raw['homepage'] ?? '').toString().trim()).isEmpty ? null : (raw['homepage'] ?? '').toString().trim(),
      source: 'radiobrowser',
      stationUuid: uuid.isEmpty ? null : uuid,
    ));
  }
  return dedupeStations(out);
}

/// Internet radio over SomaFM's channel list and Radio Browser's directory.
class RadioService {
  RadioService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Map<String, List<RadioStation>> _cache = {};
  final Map<String, String> _resolved = {};

  static const _headers = {'User-Agent': radioUserAgent, 'accept': 'application/json'};

  Future<String> _getText(String url) async {
    http.Response response;
    try {
      response = await _http.get(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw const RadioException('The radio server took too long to answer.');
    } catch (_) {
      throw const RadioException('Could not reach the radio directory.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RadioException('Radio server answered ${response.statusCode}.');
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<List<RadioStation>> fetchSomafm({bool forceRefresh = false}) async {
    if (!forceRefresh && _cache.containsKey('somafm')) return _cache['somafm']!;
    final body = await _getText(somafmChannelsUrl);
    final stations = parseSomafmJson(body);
    if (stations.isNotEmpty) _cache['somafm'] = stations;
    return stations;
  }

  Future<List<RadioStation>> _radioBrowser(String pathWithQuery) async {
    String lastError = 'no mirror answered';
    for (final host in radioBrowserHosts) {
      try {
        final body = await _getText('https://$host$pathWithQuery');
        return parseRadioBrowserJson(body);
      } on RadioException catch (error) {
        lastError = error.message;
      } catch (_) {
        // Try the next mirror.
      }
    }
    throw RadioException('Radio Browser is unreachable ($lastError).');
  }

  Future<List<RadioStation>> browse(String category, {bool forceRefresh = false}) async {
    if (!forceRefresh && _cache.containsKey(category)) return _cache[category]!;
    List<RadioStation> result;
    if (category == 'featured') {
      final soma = await _safe(fetchSomafm(forceRefresh: forceRefresh));
      final byId = {for (final s in soma) s.id: s};
      final picked = [
        for (final id in _featuredSoma)
          if (byId['somafm:$id'] != null) byId['somafm:$id']!,
      ];
      final top = await _safe(_radioBrowser('/json/stations/topvote?limit=45&hidebroken=true'));
      result = dedupeStations([...picked, ...top, ...soma]);
    } else if (category == 'somafm') {
      result = await fetchSomafm(forceRefresh: forceRefresh);
    } else {
      final recipe = _recipes[category];
      if (recipe == null) return const [];
      final soma = recipe.soma.isEmpty ? <RadioStation>[] : await _safe(fetchSomafm(forceRefresh: forceRefresh));
      final byId = {for (final s in soma) s.id: s};
      final picked = [
        for (final id in recipe.soma)
          if (byId['somafm:$id'] != null) byId['somafm:$id']!,
      ];
      final lists = await Future.wait(recipe.rb.map((path) => _safe(_radioBrowser(path))));
      result = dedupeStations([...picked, for (final list in lists) ...list]);
    }
    _cache[category] = result;
    return result;
  }

  Future<List<RadioStation>> _safe(Future<List<RadioStation>> future) async {
    try {
      return await future;
    } catch (_) {
      return const [];
    }
  }

  /// Radio Browser search, with SomaFM's own channels matched on the same words.
  Future<List<RadioStation>> search(String query) async {
    final text = query.trim().toLowerCase();
    if (text.isEmpty) return const [];
    final params = Uri(queryParameters: {
      'name': query.trim(),
      'order': 'votes',
      'reverse': 'true',
      'hidebroken': 'true',
      'limit': '60',
    }).query;
    final results = await Future.wait([
      _safe(_radioBrowser('/json/stations/search?$params')),
      _safe(_radioBrowser('/json/stations/bytag/${Uri.encodeComponent(text)}?order=votes&reverse=true&hidebroken=true&limit=25')),
    ]);
    final soma = await _safe(fetchSomafm());
    final somaMatches = soma.where((station) {
      final haystack = '${station.name} ${station.tags.join(' ')} ${station.genre} ${station.description ?? ''}'.toLowerCase();
      return haystack.contains(text);
    }).toList();
    final merged = dedupeStations([...somaMatches, for (final list in results) ...list]);
    if (merged.isEmpty) return const [];
    return merged;
  }

  /// Resolves a `.pls`/`.m3u` station to its first playable HTTPS stream.
  Future<String> resolvePlayableUrl(RadioStation station) async {
    final cached = _resolved[station.id];
    if (cached != null) return cached;
    if (station.playlistUrl == null && !isPlaylistUrl(station.streamUrl)) {
      return station.streamUrl;
    }
    try {
      final body = await _getText(station.playlistUrl ?? station.streamUrl);
      final best = pickBestStreamUrl(parsePlaylistUrls(body));
      if (best != null) {
        _resolved[station.id] = best;
        return best;
      }
    } catch (_) {
      // Fall back to the address the directory gave us.
    }
    return station.streamUrl;
  }

  void dispose() => _http.close();
}
