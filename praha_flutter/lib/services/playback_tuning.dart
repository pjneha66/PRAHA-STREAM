import 'package:shared_preferences/shared_preferences.dart';

import 'mpv_service.dart';
import 'player_extras.dart';
import 'ui_bridge.dart';

/// Playback tuning — port of the React player's night-mode audio processor,
/// peak limiter and buffer settings. The mpv engine applies them as native
/// audio filters and demuxer cache sizes; the Media3 path keeps its defaults.
class PlaybackTuning {
  PlaybackTuning._();

  static const String nightModeKey = 'praha3.playback.nightMode';
  static const String peakLimiterKey = 'praha3.playback.peakLimiter';
  static const String bufferMbKey = 'praha3.playback.bufferMb';
  static const String shadersKey = 'praha3.playback.shaders';
  static const String refreshMatchKey = 'praha3.playback.refreshMatch';

  static Future<({List<String> shaders, bool refreshMatch})> loadExtras() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      shaders: prefs.getStringList(shadersKey) ?? const [],
      refreshMatch: prefs.getBool(refreshMatchKey) ?? false,
    );
  }

  static Future<void> saveExtras({List<String>? shaders, bool? refreshMatch}) async {
    final prefs = await SharedPreferences.getInstance();
    if (shaders != null) await prefs.setStringList(shadersKey, shaders);
    if (refreshMatch != null) await prefs.setBool(refreshMatchKey, refreshMatch);
  }

  /// Applies the enabled mpv user shaders (the .hook files unpacked natively).
  static Future<void> applyShaders() async {
    final extras = await loadExtras();
    final dir = await MpvService.shaderDir();
    if (dir == null || dir.isEmpty) return;
    final chain = shaderChain(extras.shaders, (file) => '$dir/$file');
    try {
      await MpvService.setProperty('glsl-shaders', chain ?? '');
    } catch (_) {
      // Shader support is best effort.
    }
  }

  /// Matches the display refresh rate to the video once mpv knows its fps.
  static Future<void> applyRefreshRate() async {
    final extras = await loadExtras();
    if (!extras.refreshMatch) return;
    final fps = double.tryParse((await MpvService.getProperty('container-fps')) ?? '');
    if (fps == null || fps <= 0) return;
    final rate = refreshRateFor(fps);
    if (rate != null) await UiBridge.setRefreshRate(rate.toDouble());
  }

  static Future<({bool nightMode, bool peakLimiter, int bufferMb})> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      nightMode: prefs.getBool(nightModeKey) ?? false,
      peakLimiter: prefs.getBool(peakLimiterKey) ?? false,
      bufferMb: prefs.getInt(bufferMbKey) ?? 128,
    );
  }

  static Future<void> save({bool? nightMode, bool? peakLimiter, int? bufferMb}) async {
    final prefs = await SharedPreferences.getInstance();
    if (nightMode != null) await prefs.setBool(nightModeKey, nightMode);
    if (peakLimiter != null) await prefs.setBool(peakLimiterKey, peakLimiter);
    if (bufferMb != null) await prefs.setInt(bufferMbKey, bufferMb.clamp(32, 512));
  }

  /// The mpv `af` chain for the enabled processors, or null when none are on.
  static String? audioFilterChain({required bool nightMode, required bool peakLimiter}) {
    final filters = <String>[];
    if (nightMode) filters.add('acompressor=threshold=-18dB:ratio=3:attack=20:release=250:makeup=2');
    if (peakLimiter) filters.add('alimiter=limit=0.95:attack=5:release=50');
    return filters.isEmpty ? null : filters.join(',');
  }

  /// Applies the saved tuning to the running mpv engine (best effort).
  static Future<void> applyToMpv() async {
    final tuning = await load();
    final chain = audioFilterChain(nightMode: tuning.nightMode, peakLimiter: tuning.peakLimiter);
    try {
      await MpvService.setProperty('af', chain ?? '');
      final bytes = '${tuning.bufferMb.clamp(32, 512)}MiB';
      await MpvService.setProperty('demuxer-max-bytes', bytes);
      await MpvService.setProperty('demuxer-max-back-bytes', bytes);
      await MpvService.setProperty('cache-secs', '${(tuning.bufferMb / 8).round().clamp(8, 60)}');
    } catch (_) {
      // Property support depends on the loaded stream; playback continues.
    }
  }
}

