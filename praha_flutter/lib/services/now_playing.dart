import 'dart:async';

import 'package:flutter/services.dart';

class NowPlayingControl {
  final String action;
  final double? value;

  const NowPlayingControl(this.action, this.value);
}

/// Lock-screen / notification transport controls (Android media session).
/// Dart pushes the current playback snapshot; the native service posts the
/// notification and sends back play/pause/seek actions.
class NowPlayingService {
  NowPlayingService._();

  static final NowPlayingService instance = NowPlayingService._();
  static const MethodChannel _channel = MethodChannel('praha/nowplaying');

  final StreamController<NowPlayingControl> _controls = StreamController<NowPlayingControl>.broadcast();
  bool _initialised = false;

  Stream<NowPlayingControl> get controls => _controls.stream;

  void ensureInitialized() {
    if (_initialised) return;
    _initialised = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'control') {
        final map = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : const <String, dynamic>{};
        final action = '${map['action'] ?? ''}';
        final raw = map['value'];
        _controls.add(NowPlayingControl(action, raw is num ? raw.toDouble() : null));
      }
      return null;
    });
  }

  Future<void> show({
    required String title,
    String? subtitle,
    String? artworkUrl,
    bool isPlaying = false,
    int positionMs = 0,
    int durationMs = 0,
  }) =>
      _send('show', title, subtitle, artworkUrl, isPlaying, positionMs, durationMs);

  Future<void> update({
    required String title,
    String? subtitle,
    String? artworkUrl,
    bool isPlaying = false,
    int positionMs = 0,
    int durationMs = 0,
  }) =>
      _send('update', title, subtitle, artworkUrl, isPlaying, positionMs, durationMs);

  Future<void> _send(
    String method,
    String title,
    String? subtitle,
    String? artworkUrl,
    bool isPlaying,
    int positionMs,
    int durationMs,
  ) async {
    try {
      await _channel.invokeMethod(method, {
        'title': title,
        'subtitle': subtitle,
        'artworkUrl': artworkUrl,
        'isPlaying': isPlaying,
        'positionMs': positionMs,
        'durationMs': durationMs,
      });
    } on MissingPluginException {
      // Not on Android: no lock-screen card.
    } on PlatformException {
      // A notification failure never interrupts playback.
    }
  }

  Future<void> hide() async {
    try {
      await _channel.invokeMethod('hide');
    } on MissingPluginException {
      // No native service.
    } on PlatformException {
      // Ignore.
    }
  }
}
