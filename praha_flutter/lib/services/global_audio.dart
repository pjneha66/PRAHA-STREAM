import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'now_playing.dart';

/// One app-wide audio player for music, radio and audiobooks: playback keeps
/// running when its screen closes, the lock-screen card follows it, and the
/// shell's mini bar always has the current item.
class GlobalAudio extends ChangeNotifier {
  GlobalAudio._() {
    player.onPlayerStateChanged.listen((state) {
      final playing = state == PlayerState.playing;
      if (playing != _playing) {
        _playing = playing;
        _publish();
      }
    });
    NowPlayingService.instance.ensureInitialized();
    NowPlayingService.instance.controls.listen((control) {
      if (control.action == 'play') {
        resume();
      } else if (control.action == 'pause') {
        pause();
      }
    });
  }

  static final GlobalAudio instance = GlobalAudio._();

  final AudioPlayer player = AudioPlayer();

  String? _title;
  String? _subtitle;
  String? _artwork;
  bool _playing = false;
  bool _live = false;
  bool _started = false;

  String? get title => _title;
  String? get subtitle => _subtitle;
  String? get artwork => _artwork;
  bool get playing => _playing;
  bool get live => _live;
  bool get active => _started && _title != null;

  Future<void> playUrl(String url, {required String title, String? subtitle, String? artwork, bool live = false}) async {
    _title = title;
    _subtitle = subtitle;
    _artwork = artwork;
    _live = live;
    _started = true;
    _playing = true;
    notifyListeners();
    _publish(show: true);
    await player.stop();
    await player.setReleaseMode(ReleaseMode.stop);
    await player.play(UrlSource(url));
  }

  Future<void> pause() async {
    await player.pause();
  }

  Future<void> resume() async {
    if (_started) await player.resume();
  }

  Future<void> toggle() async {
    if (_playing) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> stop() async {
    _started = false;
    _playing = false;
    _title = null;
    _subtitle = null;
    _artwork = null;
    notifyListeners();
    try {
      await player.stop();
    } catch (_) {
      // Already stopped.
    }
    await NowPlayingService.instance.hide();
  }

  Future<void> _publish({bool show = false}) async {
    if (!_started || _title == null) return;
    final args = (
      title: _title!,
      subtitle: _subtitle,
      artworkUrl: _artwork,
      isPlaying: _playing,
    );
    if (show) {
      await NowPlayingService.instance.show(
        title: args.title,
        subtitle: args.subtitle,
        artworkUrl: args.artworkUrl,
        isPlaying: args.isPlaying,
      );
    } else {
      await NowPlayingService.instance.update(
        title: args.title,
        subtitle: args.subtitle,
        artworkUrl: args.artworkUrl,
        isPlaying: args.isPlaying,
      );
    }
  }
}
