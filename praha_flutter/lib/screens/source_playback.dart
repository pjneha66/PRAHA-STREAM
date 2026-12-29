import 'package:material_ui/material_ui.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../navigation.dart';
import 'player_screen.dart';

/// Plays a source list from an engine-backed source (a rule scraper or an
/// extension ecosystem): every playable http(s) row becomes a queue entry so a
/// broken one gives way to the next, exactly like the stream sheet does.
void playStreamSources(
  BuildContext context,
  List<StreamSource> streams,
  MediaItem media, {
  String? episodeLabel,
}) {
  final playable = <PlaybackSource>[];
  for (final stream in streams) {
    final url = stream.url;
    if (url == null || !RegExp(r'^https?://').hasMatch(url)) continue;
    playable.add(PlaybackSource(
      url: url,
      mediaTitle: media.title,
      subtitle: [?(episodeLabel == null || episodeLabel.isEmpty ? null : episodeLabel), stream.addonName].join(' · '),
      sourceName: stream.addonName,
      media: media,
      episodeLabel: episodeLabel,
      headers: stream.headers,
    ));
  }
  if (playable.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No playable sources for this title.')),
    );
    return;
  }
  Navigator.of(context).push(prahaRoute(PlayerScreen(queue: playable)));
}
