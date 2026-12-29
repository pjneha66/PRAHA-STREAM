import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class MpvState {
  final double position;
  final double duration;
  final bool paused;
  final bool loaded;
  final bool ended;
  final String? error;

  const MpvState({
    this.position = 0,
    this.duration = 0,
    this.paused = true,
    this.loaded = false,
    this.ended = false,
    this.error,
  });

  static MpvState fromJson(Map<String, dynamic> json) => MpvState(
        position: (json['position'] as num?)?.toDouble() ?? 0,
        duration: (json['duration'] as num?)?.toDouble() ?? 0,
        paused: json['paused'] == true,
        loaded: json['loaded'] == true,
        ended: json['ended'] == true,
        error: json['error'] is String && '${json['error']}'.isNotEmpty ? '${json['error']}' : null,
      );
}

/// The native mpv engine (libmpv from the mpv-android AAR) over a MethodChannel.
class MpvService {
  static const MethodChannel _channel = MethodChannel('praha/mpv');

  static Future<void> initialize() async {
    try {
      await _channel.invokeMethod('initialize');
    } catch (_) {
      // No native engine (non-Android build).
    }
  }

  static Future<void> load(String url, {Map<String, String> headers = const {}, double startSeconds = 0}) async {
    await _channel.invokeMethod('load', {
      'url': url,
      'headers': headers,
      'startSeconds': startSeconds,
    });
  }

  static Future<void> play() => _channel.invokeMethod('play');
  static Future<void> pause() => _channel.invokeMethod('pause');

  static Future<void> seek({required int timeMs, bool relative = false}) =>
      _channel.invokeMethod('seek', {'timeMs': timeMs, 'relative': relative});

  static Future<void> setVolume(num volume) => _channel.invokeMethod('setVolume', {'volume': volume});
  static Future<void> setRate(double rate) => _channel.invokeMethod('setRate', {'rate': rate});
  static Future<void> setProperty(String name, String value) =>
      _channel.invokeMethod('setProperty', {'name': name, 'value': value});

  static Future<String?> getProperty(String name) async {
    try {
      return await _channel.invokeMethod<String>('getProperty', {'name': name});
    } catch (_) {
      return null;
    }
  }

  static Future<String?> shaderDir() async {
    try {
      return await _channel.invokeMethod<String>('shaderDir');
    } catch (_) {
      return null;
    }
  }

  static Future<void> stop() => _channel.invokeMethod('stop');
  static Future<void> release() => _channel.invokeMethod('release');

  static Future<MpvState> state() async {
    try {
      final raw = await _channel.invokeMethod<String>('state');
      if (raw == null || raw.isEmpty) return const MpvState();
      final decoded = jsonDecode(raw);
      if (decoded is Map) return MpvState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // Fall through to the idle state.
    }
    return const MpvState();
  }
}

/// The platform view that hosts mpv's video surface.
class MpvView extends StatelessWidget {
  const MpvView({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return const ColoredBox(color: Colors.black);
    return AndroidView(
      viewType: 'praha/mpv-view',
      creationParams: const <String, dynamic>{},
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: (_) => MpvService.initialize(),
    );
  }
}
