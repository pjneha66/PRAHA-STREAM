import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/playback_tuning.dart';
import 'package:praha_stream/services/plugin_service.dart';

void main() {
  test('playback tuning builds the mpv audio filter chain', () {
    expect(PlaybackTuning.audioFilterChain(nightMode: false, peakLimiter: false), isNull);
    expect(PlaybackTuning.audioFilterChain(nightMode: true, peakLimiter: false), contains('acompressor'));
    expect(PlaybackTuning.audioFilterChain(nightMode: false, peakLimiter: true), contains('alimiter'));
    final both = PlaybackTuning.audioFilterChain(nightMode: true, peakLimiter: true)!;
    expect(both.indexOf('acompressor'), lessThan(both.indexOf('alimiter')));
  });

  test('plugin models round-trip through json and the engine shape', () {
    final plugin = PluginInfo.tryFromJson({
      'id': 'p1',
      'name': 'Provider',
      'url': 'https://repo.example/dist/v1',
      'version': '1.2',
      'types': ['movie', 'tv'],
      'vega': true,
      'catalogs': [
        {'id': 'latest', 'name': 'Latest', 'type': 'movie', 'filter': 'latest', 'search': true}
      ],
      'enabled': false,
    })!;
    expect(plugin.vega, isTrue);
    expect(plugin.kindLabel, 'Vega');
    expect(plugin.catalogs.single.filter, 'latest');
    expect(plugin.catalogs.single.search, isTrue);
    expect(plugin.toJson()['enabled'], isFalse);
    expect(plugin.toEngineJson().containsKey('enabled'), isFalse);
    expect(plugin.copyWith(enabled: true).enabled, isTrue);

    final repo = PluginRepoInfo.tryFromJson({
      'url': 'https://repo.example/repo.json',
      'name': 'Repo',
      'kind': 'vega',
      'enabled': true,
      'plugins': [plugin.toJson()],
      'installedAt': 5,
      'updatedAt': 9,
    })!;
    expect(repo.kindLabel, 'Vega manifest');
    expect(repo.enabledPluginCount, 0);
    expect(PluginRepoInfo.tryFromJson(repo.toJson())!.plugins.single.id, 'p1');
    expect(PluginInfo.tryFromJson({'id': '', 'url': 'x'}), isNull);
  });
}
