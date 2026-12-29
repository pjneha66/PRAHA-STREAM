import 'dart:convert';

import 'package:flutter/services.dart';

class NativeBridgeException implements Exception {
  final String message;
  const NativeBridgeException(this.message);
  @override
  String toString() => message;
}

/// The Android side of the app: CloudStream extensions, Hikari packages and
/// the bundled TorrServer process, over one MethodChannel (`praha/native`).
class NativeBridge {
  static const MethodChannel _channel = MethodChannel('praha/native');

  static Future<Object?> invoke(String method, [List<Object?> args = const []]) async {
    try {
      return await _channel.invokeMethod<Object?>('invoke', {'method': method, 'args': args});
    } on PlatformException catch (error) {
      throw NativeBridgeException(error.message ?? 'The native call failed.');
    } on MissingPluginException {
      throw const NativeBridgeException('This feature needs the Android app.');
    }
  }

  /// A call whose answer is a JSON string (arrays/objects from the JSON bridge).
  static Future<String> invokeText(String method, [List<Object?> args = const []]) async {
    final value = await invoke(method, args);
    return value == null ? '' : '$value';
  }

  static Future<dynamic> invokeJson(String method, [List<Object?> args = const []]) async {
    final text = await invokeText(method, args);
    if (text.trim().isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      throw const NativeBridgeException('The native side answered unreadable data.');
    }
  }

  static Future<List<Map<String, dynamic>>> invokeList(String method, [List<Object?> args = const []]) async {
    final decoded = await invokeJson(method, args);
    if (decoded is! List) return const [];
    return [
      for (final entry in decoded)
        if (entry is Map) Map<String, dynamic>.from(entry),
    ];
  }

  static Future<Map<String, dynamic>?> invokeObject(String method, [List<Object?> args = const []]) async {
    final decoded = await invokeJson(method, args);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  }
}
