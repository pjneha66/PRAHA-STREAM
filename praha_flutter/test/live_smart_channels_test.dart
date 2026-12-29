import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/live_smart_channels.dart';

void main() {
  group('smartRuleId', () {
    test('slugifies the label and falls back when there are no letters', () {
      expect(smartRuleId('Motorsports!'), 'motorsports');
      expect(smartRuleId('  Sky Sports  Main  '), 'sky-sports-main');
      expect(smartRuleId('!!!'), startsWith('rule-'));
    });
  });

  group('smartChannelMatches', () {
    test('long words match as a substring, short words only whole', () {
      expect(smartChannelMatches('Sky Sports F1 HD', ['sports']), isTrue);
      expect(smartChannelMatches('Sky Sports F1 HD', ['f1']), isTrue);
      expect(smartChannelMatches('Unit TV', ['itv']), isFalse); // "unit" is not ITV
      expect(smartChannelMatches('ITV 1 HD', ['itv']), isTrue);
      expect(smartChannelMatches('beIN Sports 2', ['beIN']), isTrue);
    });

    test('any word matches, no word matches nothing', () {
      expect(smartChannelMatches('MotoGP Racing', ['F1', 'MotoGP']), isTrue);
      expect(smartChannelMatches('Cooking Show', ['F1', 'MotoGP']), isFalse);
      expect(smartChannelMatches('Sky Sports', const []), isFalse);
      expect(smartChannelMatches('Sky Sports', ['   ']), isFalse);
    });

    test('exclude words win over matching keywords', () {
      expect(smartChannelMatches('PPV Main Event Sky Sports', ['sky'], exclude: ['ppv']), isFalse);
      expect(smartChannelMatches('Sky Sports Main Event', ['sky'], exclude: ['ppv']), isTrue);
    });
  });

  test('smartGather keeps favourites first, dedupes streams and applies the rule', () {
    const rule = SmartChannelRule(id: 'sports', label: 'Sports', keywords: ['sports', 'f1']);
    final pool = [
      ('Sky Sports F1', 'https://a/1', 'fav'),
      ('Sky Sports F1 mirror', 'https://a/1', 'm3u'), // same stream
      ('Cooking', 'https://a/2', 'm3u'),
      ('F1 Live', 'https://a/3', 'm3u'),
    ];
    final gathered = smartGather<({String name, String url, String from})>(
      rule,
      [for (final item in pool) (name: item.$1, url: item.$2, from: item.$3)],
      (c) => '${c.name} ${c.from}',
      (c) => c.url,
    );
    expect(gathered.map((c) => c.name).toList(), ['Sky Sports F1', 'F1 Live']);
    expect(gathered.first.from, 'fav');
  });

  test('rules round-trip through json and need a label and words', () {
    final rule = SmartChannelRule.fromLabel('Motorsports', ['F1', ' MotoGP ', ''], exclude: ['ppv']);
    expect(rule.id, 'motorsports');
    expect(rule.keywords, ['F1', 'MotoGP']);
    final restored = SmartChannelRule.tryFromJson(rule.toJson())!;
    expect(restored.label, 'Motorsports');
    expect(restored.keywords, ['F1', 'MotoGP']);
    expect(restored.exclude, ['ppv']);
    expect(SmartChannelRule.tryFromJson({'id': 'x', 'label': 'No words', 'keywords': <String>[]}), isNull);
  });
}
