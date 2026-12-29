import 'dart:convert';

import 'package:flutter/services.dart';

class TdPlayerState {
  final int positionMs;
  final int durationMs;
  final bool paused;
  final bool ended;
  final String? error;
  const TdPlayerState({
    this.positionMs = 0,
    this.durationMs = 0,
    this.paused = true,
    this.ended = false,
    this.error,
  });

  static TdPlayerState parse(String? raw) {
    if (raw == null || raw.isEmpty) return const TdPlayerState();
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return const TdPlayerState();
      final error = json['error'];
      return TdPlayerState(
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        paused: json['paused'] != false,
        ended: json['ended'] == true,
        error: error == null || '$error'.isEmpty ? null : '$error',
      );
    } catch (_) {
      return const TdPlayerState();
    }
  }
}

/// The native Media3 view that plays Telegram account videos (`hikari-td://`):
/// the Flutter player screen shows it as a platform view and drives it here.
class TdPlayerService {
  TdPlayerService._();

  static const MethodChannel _channel = MethodChannel('praha/td');

  static Future<void> load(String uri) async {
    try {
      await _channel.invokeMethod('load', {'uri': uri});
    } catch (_) {
      // The platform view is not attached yet.
    }
  }

  static Future<void> play() async {
    try {
      await _channel.invokeMethod('play');
    } catch (_) {}
  }

  static Future<void> pause() async {
    try {
      await _channel.invokeMethod('pause');
    } catch (_) {}
  }

  static Future<void> seek(int positionMs) async {
    try {
      await _channel.invokeMethod('seek', {'positionMs': positionMs});
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }

  static Future<TdPlayerState> state() async {
    try {
      final raw = await _channel.invokeMethod<String>('state');
      return TdPlayerState.parse(raw);
    } catch (_) {
      return const TdPlayerState();
    }
  }
}
