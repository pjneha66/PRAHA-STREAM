import 'dart:math' as math;

/// Port of services/playerExtras.ts: pure decisions the player UI is built on.

// ── Chapter marks ───────────────────────────────────────────────────────────

class PlayerChapter {
  final String title;
  final double start;

  const PlayerChapter({required this.title, required this.start});
}

class ChapterMark extends PlayerChapter {
  final double percent;

  const ChapterMark({required super.title, required super.start, required this.percent});
}

List<ChapterMark> chapterMarks(List<PlayerChapter> chapters, double durationSeconds) {
  if (!durationSeconds.isFinite || durationSeconds <= 0) return const [];
  final out = <ChapterMark>[];
  final seen = <int>{};
  for (final chapter in chapters) {
    final start = chapter.start;
    if (!start.isFinite || start < 0 || start >= durationSeconds) continue;
    final rounded = start.round();
    if (!seen.add(rounded)) continue;
    out.add(ChapterMark(title: chapter.title, start: start, percent: (start / durationSeconds) * 100));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

({PlayerChapter? current, PlayerChapter? next, int index}) chapterAt(List<PlayerChapter> chapters, double positionSeconds) {
  var index = -1;
  for (var i = 0; i < chapters.length; i++) {
    if (positionSeconds >= chapters[i].start) {
      index = i;
    } else {
      break;
    }
  }
  return (
    current: index >= 0 ? chapters[index] : null,
    next: index + 1 < chapters.length ? chapters[index + 1] : null,
    index: index,
  );
}

List<PlayerChapter> chaptersFromMpv(List<dynamic>? rows) {
  if (rows == null) return const [];
  final out = <PlayerChapter>[];
  for (final row in rows) {
    if (row is! Map) continue;
    final start = (row['time'] as num?)?.toDouble();
    if (start == null || !start.isFinite || start < 0) continue;
    final title = (row['title'] ?? '').toString().trim();
    out.add(PlayerChapter(title: title.isEmpty ? 'Chapter' : title, start: start));
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

// ── Subtitle sync ───────────────────────────────────────────────────────────

const double subtitleDelayStep = 0.1;
const double subtitleDelayLimit = 60;

double _round1(double value) => value < 0 ? -( (value.abs() * 10).round() / 10) : (value * 10).round() / 10;

double clampSubtitleDelay(double delay) {
  if (!delay.isFinite) return 0;
  return _round1(math.max(-subtitleDelayLimit, math.min(subtitleDelayLimit, delay)));
}

double stepSubtitleDelay(double delay, int direction) {
  return clampSubtitleDelay(_round1(delay) + direction * subtitleDelayStep);
}

String formatSubtitleDelay(double delay) {
  final value = clampSubtitleDelay(delay);
  final sign = value > 0 ? '+' : value < 0 ? '-' : '';
  return '$sign${value.abs().toStringAsFixed(1)} s';
}

// ── ASS style menu ──────────────────────────────────────────────────────────

class SubtitleStyle {
  final double fontSize;
  final bool bold;
  final double borderSize;
  final double background;
  final bool overrideAss;

  const SubtitleStyle({
    this.fontSize = 46,
    this.bold = false,
    this.borderSize = 2.6,
    this.background = 0.3,
    this.overrideAss = false,
  });

  SubtitleStyle copyWith({double? fontSize, bool? bold, double? borderSize, double? background, bool? overrideAss}) =>
      SubtitleStyle(
        fontSize: fontSize ?? this.fontSize,
        bold: bold ?? this.bold,
        borderSize: borderSize ?? this.borderSize,
        background: background ?? this.background,
        overrideAss: overrideAss ?? this.overrideAss,
      );
}

const SubtitleStyle defaultSubtitleStyle = SubtitleStyle();

SubtitleStyle clampSubtitleStyle(SubtitleStyle style) {
  double pick(double value, double fallback, double min, double max) =>
      value.isFinite ? math.min(max, math.max(min, value)) : fallback;
  return SubtitleStyle(
    fontSize: pick(style.fontSize, 46, 20, 96).roundToDouble(),
    bold: style.bold,
    borderSize: (pick(style.borderSize, 2.6, 0, 8) * 10).round() / 10,
    background: (pick(style.background, 0.3, 0, 1) * 100).round() / 100,
    overrideAss: style.overrideAss,
  );
}

/// mpv properties for the style; `sub-ass-override=force` is what makes a
/// style menu apply to ASS subtitles at all.
Map<String, String> subtitleStyleProperties(SubtitleStyle style) {
  final clamped = clampSubtitleStyle(style);
  return {
    'sub-font-size': '${clamped.fontSize.round()}',
    'sub-bold': clamped.bold ? 'yes' : 'no',
    'sub-border-size': '${clamped.borderSize}',
    'sub-back-color':
        '#000000${(clamped.background * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase()}',
    'sub-ass-override': clamped.overrideAss ? 'force' : 'no',
  };
}

// ── Upscaling shaders ───────────────────────────────────────────────────────

class PlayerShader {
  final String id;
  final String name;
  final String file;

  const PlayerShader({required this.id, required this.name, required this.file});
}

const List<PlayerShader> playerShaders = [
  PlayerShader(id: 'sharpen', name: 'Sharpen (mild)', file: 'sharpen.hook'),
  PlayerShader(id: 'sharpen-strong', name: 'Sharpen (strong)', file: 'sharpen-strong.hook'),
];

String? shaderChain(List<String> enabled, String Function(String file) pathOf) {
  final files = playerShaders
      .where((shader) => enabled.contains(shader.id))
      .map((shader) => pathOf(shader.file))
      .toList();
  return files.isEmpty ? null : files.join(':');
}

// ── Refresh-rate matching ───────────────────────────────────────────────────

const List<int> commonRefreshRates = [24, 25, 30, 48, 50, 60, 90, 120, 144];

int? refreshRateFor(double frameRate, {List<int> supported = commonRefreshRates}) {
  if (!frameRate.isFinite || frameRate <= 0) return null;
  final rates = supported.where((rate) => rate > 0).toList()..sort();
  if (rates.isEmpty) return null;
  final whole = frameRate.round();
  if (whole <= 0) return null;
  for (final rate in rates) {
    final multiple = (rate / whole).round();
    if (multiple >= 1 && (rate - whole * multiple).abs() <= 0.5) return rate;
  }
  return null;
}

String? formatRefreshMatch(double frameRate, [List<int> supported = commonRefreshRates]) {
  final rate = refreshRateFor(frameRate, supported: supported);
  if (rate == null) return null;
  var fps = frameRate.toStringAsFixed(3);
  fps = fps.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return '$fps fps → $rate Hz';
}
