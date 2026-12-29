import 'dart:convert';

import 'native_bridge.dart';

/// Native network tools: the loopback stream proxy, encrypted DNS for the app's
/// OkHttp clients, the DNS-only VPN tunnel, the protected embed reader and the
/// native multi-connection download queue.
class NetworkToolsService {
  NetworkToolsService._();

  static Future<int> proxyPort() async {
    try {
      final raw = await NativeBridge.invoke('getProxyPort');
      return raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<String> proxyStreamUrl(String url, Map<String, String> headers) async {
    try {
      final raw = await NativeBridge.invoke('proxyStreamUrl', [url, jsonEncode(headers)]);
      return raw == null ? '' : '$raw';
    } catch (_) {
      return '';
    }
  }

  static Future<bool> configureAppDns(String provider, bool fallback) async {
    try {
      final raw = await NativeBridge.invoke('configureAppDns', [provider, fallback]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> checkAppDns(String provider) async {
    try {
      final raw = await NativeBridge.invoke('checkAppDns', [provider]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setVpnEnabled(bool enabled, String dnsServer) async {
    try {
      final raw = await NativeBridge.invoke('setVpnEnabled', [enabled, dnsServer]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> vpnStatus() async {
    try {
      final raw = await NativeBridge.invoke('getVpnStatus');
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openProtectedEmbed(String url) async {
    try {
      final raw = await NativeBridge.invoke('openProtectedEmbed', [url]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openReaderFile(String url) async {
    try {
      final raw = await NativeBridge.invoke('openReaderFile', [url]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openArchiveLoan(String url) async {
    try {
      final raw = await NativeBridge.invoke('openArchiveLoan', [url]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  /// Loads the live Meter on a Moctale title page in a hidden WebView; the
  /// answer arrives through [UiBridge.onMoctaleMeter].
  static Future<bool> loadMoctaleMeter(String url) async {
    try {
      final raw = await NativeBridge.invoke('loadMoctaleMeter', [url]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> cancelMoctaleMeter(String url) async {
    try {
      await NativeBridge.invoke('cancelMoctaleMeter', [url]);
    } catch (_) {
      // The hidden page is already gone.
    }
  }

  /// Queues a background download in the native engine (multi-connection).
  static Future<String> queueDownload(Map<String, dynamic> options) async {
    try {
      final raw = await NativeBridge.invoke('queueHikariDownload', [jsonEncode(options)]);
      return raw == null ? '' : '$raw';
    } catch (_) {
      return '';
    }
  }

  static Future<List<Map<String, dynamic>>> nativeDownloads() async {
    try {
      final list = await NativeBridge.invokeList('hikariDownloads');
      return list;
    } catch (_) {
      return const [];
    }
  }

  static Future<Map<String, dynamic>?> downloadStatus(String id) async {
    try {
      return await NativeBridge.invokeObject('videoDownloadStatus', [id]);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> downloadAction(String id, String action) async {
    try {
      final raw = await NativeBridge.invoke('videoDownloadAction', [id, action]);
      return raw == true;
    } catch (_) {
      return false;
    }
  }
}
