import '../models/addon.dart';

/// What a stream's text tells us: resolution, seeders, size and whether it is
/// already cached by a debrid service.
class StreamInsight {
  final String? quality;
  final int? seeds;
  final double? sizeGb;
  final bool cached;
  final bool cam;
  final int score;

  const StreamInsight({
    this.quality,
    this.seeds,
    this.sizeGb,
    this.cached = false,
    this.cam = false,
    this.score = 0,
  });
}

final RegExp _resolutionPattern = RegExp(r'(2160p|4k|uhd|1440p|1080p|720p|576p|480p|360p)', caseSensitive: false);
final RegExp _seedsPattern = RegExp(r'(?:👤|seeders?|seeds?|s:)\s*[:=]?\s*(\d+)', caseSensitive: false);
final RegExp _sizePattern = RegExp(r'(\d+(?:\.\d+)?)\s*(gb|mb)', caseSensitive: false);
final RegExp _camPattern = RegExp(r'\b(cam|hdcam|hqcam|ts|telesync|tc|telecine|screener|scr)\b', caseSensitive: false);

/// Reads one stream's text. Exposed for tests and for the source sheet badges.
StreamInsight analyzeStream(String text) {
  final lower = text.toLowerCase();

  String? quality;
  final qualityMatch = _resolutionPattern.firstMatch(lower);
  if (qualityMatch != null) {
    final token = qualityMatch.group(1)!.toLowerCase();
    quality = (token == '4k' || token == 'uhd' || token == '2160p') ? '4K' : token.toUpperCase();
  }

  int? seeds;
  final seedsMatch = _seedsPattern.firstMatch(lower);
  if (seedsMatch != null) seeds = int.tryParse(seedsMatch.group(1)!);
  if (seeds == null) {
    // Bare "💾 10 GB" lines from Torrentio put the seed count in brackets too.
    final bracket = RegExp(r'\[(\d+)\]\s*$').firstMatch(lower.trim());
    if (bracket != null) seeds = int.tryParse(bracket.group(1)!);
  }

  double? sizeGb;
  final sizeMatch = _sizePattern.firstMatch(lower);
  if (sizeMatch != null) {
    final value = double.tryParse(sizeMatch.group(1)!);
    if (value != null) {
      sizeGb = sizeMatch.group(2)!.toLowerCase() == 'mb' ? value / 1024 : value;
    }
  }

  final cached = lower.contains('⚡') ||
      lower.contains('cached') ||
      lower.contains('instant') ||
      lower.contains('[c]') ||
      lower.contains('rd+') ||
      lower.contains('debrid');

  final cam = _camPattern.hasMatch(lower) && !lower.contains('web');

  var score = 0;
  switch (quality) {
    case '4K':
      score += 90;
      break;
    case '1440P':
      score += 80;
      break;
    case '1080P':
      score += 70;
      break;
    case '720P':
      score += 45;
      break;
    case '576P':
    case '480P':
      score += 25;
      break;
    case '360P':
      score += 10;
      break;
  }
  if (seeds != null) score += seeds.clamp(0, 500);
  if (sizeGb != null) score += sizeGb.clamp(0, 60).round();
  if (cached) score += 40;
  if (cam) score -= 35;
  if (lower.contains('hdr') || lower.contains('dolby vision') || lower.contains('dv')) score += 8;
  if (lower.contains('remux') || lower.contains('bluray') || lower.contains('blu-ray')) score += 6;
  if (lower.contains('web-dl') || lower.contains('webrip')) score += 4;

  return StreamInsight(
    quality: quality,
    seeds: seeds,
    sizeGb: sizeGb,
    cached: cached,
    cam: cam,
    score: score,
  );
}

const Map<String, int> _stagePriority = {
  'scraper': 0,
  'debrid': 1,
  'torrserver': 2,
  'nuvio': 3,
  'stremio': 4,
  'playtorrio': 5,
  'iptv': 6,
  'embed': 7,
};

int _stageOf(StreamSource stream) => _stagePriority[stream.sourceType ?? 'stremio'] ?? 4;

/// Ranks streams best-first: the source-priority stage first (VyseTV scrapers →
/// debrid → TorrServer → Nuvio → Stremio addons → PlayTorrio → IPTV → embeds),
/// then the quality/seeder/size score inside each stage, keeping the original
/// order for ties.
List<StreamSource> rankStreams(List<StreamSource> streams) {
  final indexed = <({int index, StreamSource stream, int score, int stage})>[];
  for (var i = 0; i < streams.length; i++) {
    final stream = streams[i];
    var score = analyzeStream(stream.analysisText).score;
    // A playable URL beats an infoHash-only stream: one plays right now.
    if (stream.playable) score += 30;
    indexed.add((index: i, stream: stream, score: score, stage: _stageOf(stream)));
  }
  indexed.sort((a, b) {
    final byStage = a.stage.compareTo(b.stage);
    if (byStage != 0) return byStage;
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    return a.index.compareTo(b.index);
  });
  return [for (final entry in indexed) entry.stream];
}
