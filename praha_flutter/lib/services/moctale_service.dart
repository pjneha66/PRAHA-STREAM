import 'dart:convert';

import 'package:http/http.dart' as http;

class MoctaleBucket {
  final String label;
  final double percent;
  const MoctaleBucket(this.label, this.percent);
}

class MoctaleResult {
  final String url;
  final List<MoctaleBucket> buckets;
  final bool noReviews;
  final int? score;
  final int? votes;
  const MoctaleResult({required this.url, this.buckets = const [], this.noReviews = false, this.score, this.votes});
}

/// Moctale community meter (via the PRAHA relay): Perfection / Go for it /
/// Timepass / Skip percentages for a title. Null when unavailable.
class MoctaleService {
  MoctaleService._();

  static const _labels = ['Perfection', 'Go for it', 'Timepass', 'Skip'];

  static MoctaleResult? parse(dynamic body) {
    if (body is! Map) return null;
    final url = '${body['url'] ?? ''}';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host != 'www.moctale.in' || !uri.path.startsWith('/content/')) return null;
    if (body['state'] == 'unavailable') return MoctaleResult(url: url);
    if (body['state'] != 'ready' || body['buckets'] is! List) return null;
    final raw = body['buckets'] as List;
    if (raw.length != _labels.length) return null;
    final buckets = <MoctaleBucket>[];
    for (var i = 0; i < raw.length; i++) {
      final entry = raw[i];
      if (entry is! Map || entry['label'] != _labels[i]) return null;
      final percent = entry['percent'];
      if (percent is! num || percent < 0 || percent > 100) return null;
      buckets.add(MoctaleBucket(_labels[i], percent.toDouble()));
    }
    final score = body['score'];
    final votes = body['votes'];
    return MoctaleResult(
      url: url,
      buckets: buckets,
      noReviews: body['noReviews'] == true,
      score: score is num && score == score.roundToDouble() ? score.toInt() : null,
      votes: votes is num && votes > 0 ? votes.toInt() : null,
    );
  }

  static Future<MoctaleResult?> fetch({required String title, required String year, required String type}) async {
    if (title.trim().isEmpty || !RegExp(r'^\d{4}$').hasMatch(year)) return null;
    try {
      final relay = Uri.parse('https://praha-stream-relay.vercel.app/api/relay').replace(queryParameters: {
        'route': '/moctale-meter',
        'title': title.trim(),
        'year': year,
        'type': type,
      });
      final response = await http.get(relay).timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } catch (_) {
      return null;
    }
  }
}
