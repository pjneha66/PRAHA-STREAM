import 'package:flutter/services.dart';

/// Android activity helpers: picture-in-picture.
class UiBridge {
  UiBridge._();

  static const MethodChannel _channel = MethodChannel('praha/ui');

  /// Set once so the native Moctale meter's answer reaches the open details
  /// card (`{"state":"ready", …}` JSON).
  static void Function(String raw)? onMoctaleMeter;
  static bool _handlerInstalled = false;

  static void ensureHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'moctaleMeter' && call.arguments is String) {
        onMoctaleMeter?.call(call.arguments as String);
      }
      return null;
    });
  }

  static Future<bool> pipAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('pipAvailable') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setRefreshRate(double? hz) async {
    try {
      await _channel.invokeMethod('setRefreshRate', {'hz': hz ?? 0});
    } catch (_) {
      // Platform without refresh-rate control.
    }
  }

  static Future<bool> openExternalPlayer(String url, {String title = '', String package = '', String mime = 'video/*'}) async {
    try {
      return await _channel.invokeMethod<bool>('openExternalPlayer', {
            'url': url,
            'title': title,
            'package': package,
            'mime': mime,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> enterPip({int width = 16, int height = 9}) async {
    try {
      return await _channel.invokeMethod<bool>('enterPip', {'width': width, 'height': height}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
