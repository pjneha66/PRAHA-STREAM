import 'package:flutter/services.dart';

/// Android activity helpers: picture-in-picture.
class UiBridge {
  UiBridge._();

  static const MethodChannel _channel = MethodChannel('praha/ui');

  static Future<bool> pipAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('pipAvailable') ?? false;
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
