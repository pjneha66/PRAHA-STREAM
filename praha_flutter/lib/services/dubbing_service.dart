import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class DubException implements Exception {
  final String message;
  const DubException(this.message);
  @override
  String toString() => message;
}

class DubCue {
  final double start;
  final double end;
  final String text;
  const DubCue({required this.start, required this.end, required this.text});
}

/// Port of the React app's `services/dubbing.ts`: subtitle cue parsing (SRT,
/// VTT and ASS), Google translation, and speech timing for the dub voice.
class DubbingService {
  DubbingService({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// The languages the Dub Studio offers, matching the full app's list.
  static const List<({String code, String name})> languages = [
    (code: 'en', name: 'English'),
    (code: 'hi', name: 'Hindi'),
    (code: 'es', name: 'Spanish'),
    (code: 'fr', name: 'French'),
    (code: 'de', name: 'German'),
    (code: 'pt', name: 'Portuguese'),
    (code: 'ja', name: 'Japanese'),
    (code: 'ko', name: 'Korean'),
    (code: 'ar', name: 'Arabic'),
    (code: 'ta', name: 'Tamil'),
    (code: 'te', name: 'Telugu'),
    (code: 'bn', name: 'Bengali'),
  ];

  static int? _parseTimestampToMs(String raw) {
    final cleaned = raw.trim().replaceAll(',', '.');
    final match = RegExp(r'^(?:(\d{1,2}):)?(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
    final millis = int.tryParse((match.group(4) ?? '0').padRight(3, '0')) ?? 0;
    return ((hours * 3600) + (minutes * 60) + seconds) * 1000 + millis;
  }

  static String _formatVttTimestamp(int ms) {
    final clamped = ms < 0 ? 0 : ms;
    final hours = clamped ~/ 3600000;
    final minutes = (clamped % 3600000) ~/ 60000;
    final seconds = (clamped % 60000) ~/ 1000;
    final millis = clamped % 1000;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.${millis.toString().padLeft(3, '0')}';
  }

  /// Shifts WebVTT/SRT/ASS timestamps by [offsetSeconds] and normalises the
  /// text into valid WebVTT — the same conversion the full app uses.
  static String convertToWebVtt(String rawContent, {double offsetSeconds = 0}) {
    final offsetMs = (offsetSeconds * 1000).round();
    var normalized = rawContent.replaceAll(RegExp('^\ufeff'), '').replaceAll(RegExp(r'\r\n?'), '\n').trim();

    // Basic ASS/SSA Dialogue parser.
    if (RegExp(r'\[Events\]', caseSensitive: false).hasMatch(normalized) &&
        RegExp(r'^Dialogue:', multiLine: true).hasMatch(normalized)) {
      final cues = <String>['WEBVTT', ''];
      for (final line in normalized.split('\n')) {
        if (!line.startsWith('Dialogue:')) continue;
        final parts = line.substring('Dialogue:'.length).split(',');
        if (parts.length < 10) continue;
        final startMs = _parseTimestampToMs(parts[1]);
        final endMs = _parseTimestampToMs(parts[2]);
        if (startMs == null || endMs == null) continue;
        final text = parts.sublist(9).join(',').replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll(RegExp(r'\\N', caseSensitive: false), '\n').trim();
        if (text.isEmpty) continue;
        cues.add('${_formatVttTimestamp(startMs + offsetMs)} --> ${_formatVttTimestamp(endMs + offsetMs)}');
        cues.add(text);
        cues.add('');
      }
      return cues.join('\n');
    }

    final lines = normalized.split('\n');
    final output = <String>['WEBVTT', ''];
    final startIndex = lines.isNotEmpty && RegExp(r'^WEBVTT\b', caseSensitive: false).hasMatch(lines.first) ? 1 : 0;
    for (var i = startIndex; i < lines.length; i += 1) {
      final line = lines[i];
      // Skip standalone numeric SRT cue indices right above a timing line.
      if (RegExp(r'^\d+$').hasMatch(line.trim()) && i + 1 < lines.length && lines[i + 1].contains('-->')) {
        continue;
      }
      if (line.contains('-->')) {
        final split = line.split('-->');
        final rawStart = split.first;
        final restParts = (split.length > 1 ? split[1] : '').trim().split(RegExp(r'\s+'));
        final rawEnd = restParts.isNotEmpty ? restParts.first : '';
        final cueSettings = restParts.length > 1 ? restParts.sublist(1).join(' ') : '';
        final startMs = _parseTimestampToMs(rawStart);
        final endMs = _parseTimestampToMs(rawEnd);
        if (startMs != null && endMs != null) {
          final header = '${_formatVttTimestamp(startMs + offsetMs)} --> ${_formatVttTimestamp(endMs + offsetMs)}';
          output.add(cueSettings.isNotEmpty ? '$header $cueSettings' : header);
          continue;
        }
      }
      output.add(line);
    }
    return output.join('\n');
  }

  /// Parses SRT/VTT/ASS text into timed cues, sorted by start time.
  static List<DubCue> parseDubCues(String raw) {
    final blocks = convertToWebVtt(raw).split(RegExp(r'\n\s*\n'));
    final cues = <DubCue>[];
    for (final block in blocks) {
      final rows = block.split('\n');
      final timingIndex = rows.indexWhere((line) => line.contains(' --> '));
      if (timingIndex < 0) continue;
      final match = RegExp(r'^(\d+):(\d+):(\d+)\.(\d+) --> (\d+):(\d+):(\d+)\.(\d+)').firstMatch(rows[timingIndex]);
      if (match == null) continue;
      final start = int.parse(match.group(1)!) * 3600 +
          int.parse(match.group(2)!) * 60 +
          int.parse(match.group(3)!) +
          int.parse(match.group(4)!.padRight(3, '0')) / 1000;
      final end = int.parse(match.group(5)!) * 3600 +
          int.parse(match.group(6)!) * 60 +
          int.parse(match.group(7)!) +
          int.parse(match.group(8)!.padRight(3, '0')) / 1000;
      final text = rows.sublist(timingIndex + 1).join(' ').replaceAll(RegExp(r'<[^>]*>'), '').trim();
      if (text.isEmpty) continue;
      cues.add(DubCue(start: start, end: end, text: text));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  /// The speech rate that fits a cue's words into its own time slot.
  static double speechRate(DubCue cue, double playbackRate) {
    final words = cue.text.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;
    final seconds = cue.end - cue.start;
    final rate = words / ((seconds < 0.5 ? 0.5 : seconds) / playbackRate * 2.6);
    return rate.clamp(0.8, 2.0).toDouble();
  }

  static String decodeTranslation(String value) => value
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m.group(1)!)))
      .replaceAllMapped(RegExp(r'&#x([\da-f]+);', caseSensitive: false), (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)))
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');

  Future<String> translateText(String text, String target, {String key = ''}) async {
    if (key.trim().isNotEmpty) {
      final [cue] = await translateCues([DubCue(start: 0, end: 3, text: text)], target, key: key);
      return cue.text;
    }
    final uri = Uri.parse('https://translate.googleapis.com/translate_a/single').replace(queryParameters: {
      'client': 'gtx',
      'sl': 'auto',
      'tl': target,
      'dt': 't',
      'q': text,
    });
    http.Response response;
    try {
      response = await _http.get(uri).timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const DubException('Google translation could not be reached.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DubException('Google translation returned HTTP ${response.statusCode}.');
    }
    try {
      final parsed = jsonDecode(utf8.decode(response.bodyBytes));
      final parts = parsed is List && parsed.isNotEmpty ? parsed.first : null;
      final translated = parts is List
          ? parts.map((fragment) => fragment is List && fragment.isNotEmpty ? '${fragment.first}' : '').join().trim()
          : '';
      if (translated.isEmpty) throw const DubException('Google returned an empty translation.');
      return translated;
    } catch (error) {
      if (error is DubException) rethrow;
      throw const DubException('Google returned an unreadable translation.');
    }
  }

  /// Translates cues with Google Translate v2 (batches of 40) when [key] is
  /// set, or through the free endpoint otherwise. Duplicate lines are asked
  /// once.
  Future<List<DubCue>> translateCues(List<DubCue> cues, String target, {String key = ''}) async {
    final translations = <String, String>{};
    final unique = <String>{for (final cue in cues) cue.text}.toList();
    if (key.trim().isEmpty) {
      for (final line in unique) {
        translations[line] = await translateText(line, target);
      }
    } else {
      for (var i = 0; i < unique.length; i += 40) {
        final batch = unique.sublist(i, i + 40 > unique.length ? unique.length : i + 40);
        http.Response response;
        try {
          response = await _http
              .post(
                Uri.parse('https://translation.googleapis.com/language/translate/v2'),
                headers: {'Content-Type': 'application/json', 'X-Goog-Api-Key': key.trim()},
                body: jsonEncode({'q': batch, 'target': target, 'format': 'text'}),
              )
              .timeout(const Duration(seconds: 20));
        } catch (_) {
          throw const DubException('Google Translate could not be reached.');
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw DubException('Google Translate returned HTTP ${response.statusCode}.');
        }
        final parsed = jsonDecode(utf8.decode(response.bodyBytes));
        final values = parsed is Map && parsed['data'] is Map ? (parsed['data'] as Map)['translations'] : null;
        if (values is! List || values.length != batch.length) {
          throw const DubException('Google Translate returned an incomplete translation.');
        }
        for (var index = 0; index < batch.length; index += 1) {
          final entry = values[index];
          final text = entry is Map && entry['translatedText'] != null ? '${entry['translatedText']}' : batch[index];
          translations[batch[index]] = decodeTranslation(text);
        }
      }
    }
    return [for (final cue in cues) DubCue(start: cue.start, end: cue.end, text: translations[cue.text] ?? cue.text)];
  }

  void dispose() => _http.close();
}

/// The Android text-to-speech bridge for the Dub Studio (`praha/dub` channel
/// in MainActivity). Device voices only — online voices and downloadable
/// Piper voices are not ported yet.
class DubTts {
  static const MethodChannel _channel = MethodChannel('praha/dub');

  static Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> speak(String text, String language, double rate) async {
    try {
      await _channel.invokeMethod('speak', {'text': text, 'language': language, 'rate': rate});
    } catch (_) {
      // A device without a speech engine simply stays silent.
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {
      // Nothing was speaking.
    }
  }

  /// Google Translate's voice, synthesized natively and returned as MP3 bytes.
  static Future<List<int>?> googleVoice(String text, String language) async {
    try {
      final encoded = await _channel.invokeMethod<String>('googleVoice', {'text': text, 'language': language});
      if (encoded == null || encoded.isEmpty) return null;
      return base64Decode(encoded);
    } catch (_) {
      return null;
    }
  }

  /// Languages that ship a downloadable Piper voice pack (English, Hindi).
  static const List<String> piperLanguages = ['en', 'hi'];

  static Future<bool> piperReady(String language) async {
    try {
      return await _channel.invokeMethod<bool>('piperReady', {'language': language}) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> piperInstall(String language) async {
    try {
      return await _channel.invokeMethod<bool>('piperInstall', {'language': language}) ?? false;
    } catch (error) {
      throw DubException(error.toString().replaceFirst(RegExp(r'^PlatformException\([^,]*,\s*'), '').replaceFirst(RegExp(r',.*$'), ''));
    }
  }

  /// Piper's offline voice for [text], returned as WAV bytes.
  static Future<List<int>?> piperVoice(String text, String language) async {
    try {
      final encoded = await _channel.invokeMethod<String>('piperVoice', {
        'text': text.length > 420 ? text.substring(0, 420) : text,
        'language': language,
      });
      if (encoded == null || encoded.isEmpty) return null;
      return base64Decode(encoded);
    } catch (_) {
      return null;
    }
  }
}
