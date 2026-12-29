import '../models/addon.dart';

/// Parses an M3U / M3U8 playlist into channels.
///
/// Handles `#EXTINF` attributes (quoted), the name after the first comma that
/// sits outside quotes, `#EXTGRP` group overrides, CRLF line endings, blank
/// lines and extra `#` directives such as `#EXTVLCOPT`. Only http(s)/rtmp/rtsp
/// URLs are kept, and a URL is never listed twice.
List<IptvChannel> parseM3u(String content) {
  if (content.startsWith('\uFEFF')) {
    content = content.substring(1);
  }
  final channels = <IptvChannel>[];
  final seenUrls = <String>{};

  var pendingName = '';
  var pendingLogo = '';
  var pendingGroup = 'Ungrouped';

  for (final rawLine in content.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      final parsed = _parseExtInf(line);
      pendingName = parsed.name;
      pendingLogo = parsed.logo;
      pendingGroup = parsed.group.isEmpty ? 'Ungrouped' : parsed.group;
      continue;
    }
    if (line.startsWith('#EXTGRP:')) {
      final group = line.substring('#EXTGRP:'.length).trim();
      if (group.isNotEmpty) pendingGroup = group;
      continue;
    }
    if (line.startsWith('#')) {
      // #EXTM3U, #EXTVLCOPT, #EXT-X-* and friends carry no channel data here.
      continue;
    }

    if (!_looksLikeUrl(line)) continue;
    if (!seenUrls.add(line)) continue;

    final name = pendingName.isNotEmpty ? pendingName : _nameFromUrl(line);
    channels.add(IptvChannel(
      name: name,
      url: line,
      logo: pendingLogo,
      group: pendingGroup.isEmpty ? 'Ungrouped' : pendingGroup,
    ));

    pendingName = '';
    pendingLogo = '';
    pendingGroup = 'Ungrouped';
  }

  return channels;
}

bool _looksLikeUrl(String line) {
  final lower = line.toLowerCase();
  return lower.startsWith('http://') ||
      lower.startsWith('https://') ||
      lower.startsWith('rtmp://') ||
      lower.startsWith('rtsp://') ||
      lower.startsWith('udp://');
}

String _nameFromUrl(String url) {
  final stripped = url.split('?').first.replaceAll(RegExp(r'/+$'), '');
  final last = stripped.split('/').last;
  return last.isEmpty ? 'Channel' : last;
}

class _ExtInf {
  final String name;
  final String logo;
  final String group;
  const _ExtInf({required this.name, required this.logo, required this.group});
}

_ExtInf _parseExtInf(String line) {
  // Find the comma that separates attributes from the display name, skipping
  // commas that live inside a quoted attribute value.
  var inQuotes = false;
  var commaIndex = -1;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') inQuotes = !inQuotes;
    if (ch == ',' && !inQuotes) {
      commaIndex = i;
      break;
    }
  }
  final attrPart = commaIndex == -1 ? line : line.substring(0, commaIndex);
  final name = commaIndex == -1 ? '' : line.substring(commaIndex + 1).trim();

  String attr(String key) {
    final quoted = RegExp('$key\\s*=\\s*"([^"]*)"', caseSensitive: false).firstMatch(attrPart);
    if (quoted != null) return quoted.group(1)!.trim();
    final bare = RegExp('$key\\s*=\\s*([^\\s]+)', caseSensitive: false).firstMatch(attrPart);
    return bare?.group(1)?.trim() ?? '';
  }

  return _ExtInf(
    name: name.isEmpty ? attr('tvg-name') : name,
    logo: attr('tvg-logo'),
    group: attr('group-title'),
  );
}
