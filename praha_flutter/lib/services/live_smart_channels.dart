/// VyseTV's smart channel groups, as pure decisions (port of the React app's
/// services/liveTv/liveSmartChannels.ts and HardcodedChannels.matches).
///
/// A rule is a name and its words. Short words (3 characters or fewer) match
/// only whole words, so "ITV" does not match "Unit"; longer words match as a
/// substring. Any word matching puts a channel in the group, unless one of the
/// rule's exclude words matches first.
class SmartChannelRule {
  final String id;
  final String label;
  final List<String> keywords;
  final List<String> exclude;

  const SmartChannelRule({
    required this.id,
    required this.label,
    required this.keywords,
    this.exclude = const [],
  });

  factory SmartChannelRule.fromLabel(String label, List<String> keywords, {List<String> exclude = const []}) {
    final cleanLabel = label.trim();
    return SmartChannelRule(
      id: smartRuleId(cleanLabel),
      label: cleanLabel,
      keywords: keywords.map((k) => k.trim()).where((k) => k.isNotEmpty).toList(),
      exclude: exclude.map((k) => k.trim()).where((k) => k.isNotEmpty).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'keywords': keywords,
        'exclude': exclude,
      };

  static SmartChannelRule? tryFromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final label = (json['label'] ?? '').toString().trim();
    final keywords = (json['keywords'] as List?)?.map((k) => k.toString().trim()).where((k) => k.isNotEmpty).toList() ??
        const <String>[];
    if (id.isEmpty || label.isEmpty || keywords.isEmpty) return null;
    final exclude = (json['exclude'] as List?)?.map((k) => k.toString().trim()).where((k) => k.isNotEmpty).toList() ??
        const <String>[];
    return SmartChannelRule(id: id, label: label, keywords: keywords, exclude: exclude);
  }
}

/// A label as the rule's key: `Motorsports!` is `motorsports`.
String smartRuleId(String label) {
  final slug = label
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isNotEmpty) return slug;
  return 'rule-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
}

/// Whether a channel name/description matches [keywords].
///
/// Exclude words win first (substring, case-insensitive). Each keyword is
/// tested in order; keywords of 3 characters or fewer must stand as a whole
/// word, longer ones match as a substring. Any match returns true.
bool smartChannelMatches(String haystack, List<String> keywords, {List<String> exclude = const []}) {
  final lower = haystack.toLowerCase();
  for (final ex in exclude) {
    final clean = ex.trim().toLowerCase();
    if (clean.isNotEmpty && lower.contains(clean)) return false;
  }
  for (final kw in keywords) {
    final clean = kw.trim().toLowerCase();
    if (clean.isEmpty) continue;
    if (clean.length <= 3) {
      final escaped = RegExp.escape(clean);
      if (RegExp('(?:^|[^a-zA-Z0-9])$escaped(?:\$|[^a-zA-Z0-9])').hasMatch(lower)) return true;
    } else if (lower.contains(clean)) {
      return true;
    }
  }
  return false;
}

/// The channels one rule gathers, in the order given, each stream once — so
/// callers can put favourites first and duplicates collapse behind them.
List<T> smartGather<T>(SmartChannelRule rule, List<T> channels, String Function(T) haystackOf, String Function(T) urlOf) {
  final seen = <String>{};
  final out = <T>[];
  for (final channel in channels) {
    final url = urlOf(channel).trim();
    if (url.isNotEmpty && seen.contains(url)) continue;
    if (!smartChannelMatches(haystackOf(channel), rule.keywords, exclude: rule.exclude)) continue;
    if (url.isNotEmpty) seen.add(url);
    out.add(channel);
  }
  return out;
}
