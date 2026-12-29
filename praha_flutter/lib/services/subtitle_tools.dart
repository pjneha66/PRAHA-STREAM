import 'dart:convert';
import 'dart:typed_data';

/// Port of services/subtitleService.ts + subtitleCharset.ts: decodes subtitle
/// files in whatever encoding they arrived in and normalises SRT/ASS/VTT into
/// WebVTT cues, plus the pure helpers the player's subtitle menu uses.

/// Single-byte codepage tables for the legacy encodings subtitle files use
/// most. Generated from the Unicode codepage maps (bytes 0x80–0xFF).
const Map<String, String> _codepageHigh = {
  'windows-1251':
      '\u{0402}\u{0403}\u{201A}\u{0453}\u{201E}\u{2026}\u{2020}\u{2021}\u{20AC}\u{2030}\u{0409}\u{2039}\u{040A}\u{040C}\u{040B}\u{040F}\u{0452}\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}?\u{2122}\u{0459}\u{203A}\u{045A}\u{045C}\u{045B}\u{045F}\u{00A0}\u{040E}\u{045E}\u{0408}\u{00A4}\u{0490}\u{00A6}\u{00A7}\u{0401}\u{00A9}\u{0404}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{0407}\u{00B0}\u{00B1}\u{0406}\u{0456}\u{0491}\u{00B5}\u{00B6}\u{00B7}\u{0451}\u{2116}\u{0454}\u{00BB}\u{0458}\u{0405}\u{0455}\u{0457}\u{0410}\u{0411}\u{0412}\u{0413}\u{0414}\u{0415}\u{0416}\u{0417}\u{0418}\u{0419}\u{041A}\u{041B}\u{041C}\u{041D}\u{041E}\u{041F}\u{0420}\u{0421}\u{0422}\u{0423}\u{0424}\u{0425}\u{0426}\u{0427}\u{0428}\u{0429}\u{042A}\u{042B}\u{042C}\u{042D}\u{042E}\u{042F}\u{0430}\u{0431}\u{0432}\u{0433}\u{0434}\u{0435}\u{0436}\u{0437}\u{0438}\u{0439}\u{043A}\u{043B}\u{043C}\u{043D}\u{043E}\u{043F}\u{0440}\u{0441}\u{0442}\u{0443}\u{0444}\u{0445}\u{0446}\u{0447}\u{0448}\u{0449}\u{044A}\u{044B}\u{044C}\u{044D}\u{044E}\u{044F}',
  'windows-1250':
      '\u{20AC}?\u{201A}?\u{201E}\u{2026}\u{2020}\u{2021}?\u{2030}\u{0160}\u{2039}\u{015A}\u{0164}\u{017D}\u{0179}?\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}?\u{2122}\u{0161}\u{203A}\u{015B}\u{0165}\u{017E}\u{017A}\u{00A0}\u{02C7}\u{02D8}\u{0141}\u{00A4}\u{0104}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{015E}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{017B}\u{00B0}\u{00B1}\u{02DB}\u{0142}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{0105}\u{015F}\u{00BB}\u{013D}\u{02DD}\u{013E}\u{017C}\u{0154}\u{00C1}\u{00C2}\u{0102}\u{00C4}\u{0139}\u{0106}\u{00C7}\u{010C}\u{00C9}\u{0118}\u{00CB}\u{011A}\u{00CD}\u{00CE}\u{010E}\u{0110}\u{0143}\u{0147}\u{00D3}\u{00D4}\u{0150}\u{00D6}\u{00D7}\u{0158}\u{016E}\u{00DA}\u{0170}\u{00DC}\u{00DD}\u{0162}\u{00DF}\u{0155}\u{00E1}\u{00E2}\u{0103}\u{00E4}\u{013A}\u{0107}\u{00E7}\u{010D}\u{00E9}\u{0119}\u{00EB}\u{011B}\u{00ED}\u{00EE}\u{010F}\u{0111}\u{0144}\u{0148}\u{00F3}\u{00F4}\u{0151}\u{00F6}\u{00F7}\u{0159}\u{016F}\u{00FA}\u{0171}\u{00FC}\u{00FD}\u{0163}\u{02D9}',
  'windows-1252':
      '\u{20AC}?\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}\u{02C6}\u{2030}\u{0160}\u{2039}\u{0152}?\u{017D}??\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{02DC}\u{2122}\u{0161}\u{203A}\u{0153}?\u{017E}\u{0178}\u{00A0}\u{00A1}\u{00A2}\u{00A3}\u{00A4}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{00AA}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{00AF}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{00B9}\u{00BA}\u{00BB}\u{00BC}\u{00BD}\u{00BE}\u{00BF}\u{00C0}\u{00C1}\u{00C2}\u{00C3}\u{00C4}\u{00C5}\u{00C6}\u{00C7}\u{00C8}\u{00C9}\u{00CA}\u{00CB}\u{00CC}\u{00CD}\u{00CE}\u{00CF}\u{00D0}\u{00D1}\u{00D2}\u{00D3}\u{00D4}\u{00D5}\u{00D6}\u{00D7}\u{00D8}\u{00D9}\u{00DA}\u{00DB}\u{00DC}\u{00DD}\u{00DE}\u{00DF}\u{00E0}\u{00E1}\u{00E2}\u{00E3}\u{00E4}\u{00E5}\u{00E6}\u{00E7}\u{00E8}\u{00E9}\u{00EA}\u{00EB}\u{00EC}\u{00ED}\u{00EE}\u{00EF}\u{00F0}\u{00F1}\u{00F2}\u{00F3}\u{00F4}\u{00F5}\u{00F6}\u{00F7}\u{00F8}\u{00F9}\u{00FA}\u{00FB}\u{00FC}\u{00FD}\u{00FE}\u{00FF}',
  'windows-1254':
      '\u{20AC}?\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}\u{02C6}\u{2030}\u{0160}\u{2039}\u{0152}????\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{02DC}\u{2122}\u{0161}\u{203A}\u{0153}??\u{0178}\u{00A0}\u{00A1}\u{00A2}\u{00A3}\u{00A4}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{00AA}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{00AF}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{00B9}\u{00BA}\u{00BB}\u{00BC}\u{00BD}\u{00BE}\u{00BF}\u{00C0}\u{00C1}\u{00C2}\u{00C3}\u{00C4}\u{00C5}\u{00C6}\u{00C7}\u{00C8}\u{00C9}\u{00CA}\u{00CB}\u{00CC}\u{00CD}\u{00CE}\u{00CF}\u{011E}\u{00D1}\u{00D2}\u{00D3}\u{00D4}\u{00D5}\u{00D6}\u{00D7}\u{00D8}\u{00D9}\u{00DA}\u{00DB}\u{00DC}\u{0130}\u{015E}\u{00DF}\u{00E0}\u{00E1}\u{00E2}\u{00E3}\u{00E4}\u{00E5}\u{00E6}\u{00E7}\u{00E8}\u{00E9}\u{00EA}\u{00EB}\u{00EC}\u{00ED}\u{00EE}\u{00EF}\u{011F}\u{00F1}\u{00F2}\u{00F3}\u{00F4}\u{00F5}\u{00F6}\u{00F7}\u{00F8}\u{00F9}\u{00FA}\u{00FB}\u{00FC}\u{0131}\u{015F}\u{00FF}',
  'windows-1255':
      '\u{20AC}?\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}\u{02C6}\u{2030}?\u{2039}?????\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{02DC}\u{2122}?\u{203A}????\u{00A0}\u{00A1}\u{00A2}\u{00A3}\u{20AA}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{00D7}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{00AF}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{00B9}\u{00F7}\u{00BB}\u{00BC}\u{00BD}\u{00BE}\u{00BF}\u{05B0}\u{05B1}\u{05B2}\u{05B3}\u{05B4}\u{05B5}\u{05B6}\u{05B7}\u{05B8}\u{05B9}?\u{05BB}\u{05BC}\u{05BD}\u{05BE}\u{05BF}\u{05C0}\u{05C1}\u{05C2}\u{05C3}\u{05F0}\u{05F1}\u{05F2}\u{05F3}\u{05F4}???????\u{05D0}\u{05D1}\u{05D2}\u{05D3}\u{05D4}\u{05D5}\u{05D6}\u{05D7}\u{05D8}\u{05D9}\u{05DA}\u{05DB}\u{05DC}\u{05DD}\u{05DE}\u{05DF}\u{05E0}\u{05E1}\u{05E2}\u{05E3}\u{05E4}\u{05E5}\u{05E6}\u{05E7}\u{05E8}\u{05E9}\u{05EA}??\u{200E}\u{200F}?',
  'windows-1256':
      '\u{20AC}\u{067E}\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}\u{02C6}\u{2030}\u{0679}\u{2039}\u{0152}\u{0686}\u{0698}\u{0688}\u{06AF}\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{06A9}\u{2122}\u{0691}\u{203A}\u{0153}\u{200C}\u{200D}\u{06BA}\u{00A0}\u{060C}\u{00A2}\u{00A3}\u{00A4}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}\u{06BE}\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{00AF}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{00B4}\u{00B5}\u{00B6}\u{00B7}\u{00B8}\u{00B9}\u{061B}\u{00BB}\u{00BC}\u{00BD}\u{00BE}\u{061F}\u{06C1}\u{0621}\u{0622}\u{0623}\u{0624}\u{0625}\u{0626}\u{0627}\u{0628}\u{0629}\u{062A}\u{062B}\u{062C}\u{062D}\u{062E}\u{062F}\u{0630}\u{0631}\u{0632}\u{0633}\u{0634}\u{0635}\u{0636}\u{00D7}\u{0637}\u{0638}\u{0639}\u{063A}\u{0640}\u{0641}\u{0642}\u{0643}\u{00E0}\u{0644}\u{00E2}\u{0645}\u{0646}\u{0647}\u{0648}\u{00E7}\u{00E8}\u{00E9}\u{00EA}\u{00EB}\u{0649}\u{064A}\u{00EE}\u{00EF}\u{064B}\u{064C}\u{064D}\u{064E}\u{00F4}\u{064F}\u{0650}\u{00F7}\u{0651}\u{00F9}\u{0652}\u{00FB}\u{00FC}\u{200E}\u{200F}\u{06D2}',
  'windows-1253':
      '\u{20AC}?\u{201A}\u{0192}\u{201E}\u{2026}\u{2020}\u{2021}?\u{2030}?\u{2039}?????\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}?\u{2122}?\u{203A}????\u{00A0}\u{0385}\u{0386}\u{00A3}\u{00A4}\u{00A5}\u{00A6}\u{00A7}\u{00A8}\u{00A9}?\u{00AB}\u{00AC}\u{00AD}\u{00AE}\u{2015}\u{00B0}\u{00B1}\u{00B2}\u{00B3}\u{0384}\u{00B5}\u{00B6}\u{00B7}\u{0388}\u{0389}\u{038A}\u{00BB}\u{038C}\u{00BD}\u{038E}\u{038F}\u{0390}\u{0391}\u{0392}\u{0393}\u{0394}\u{0395}\u{0396}\u{0397}\u{0398}\u{0399}\u{039A}\u{039B}\u{039C}\u{039D}\u{039E}\u{039F}\u{03A0}\u{03A1}?\u{03A3}\u{03A4}\u{03A5}\u{03A6}\u{03A7}\u{03A8}\u{03A9}\u{03AA}\u{03AB}\u{03AC}\u{03AD}\u{03AE}\u{03AF}\u{03B0}\u{03B1}\u{03B2}\u{03B3}\u{03B4}\u{03B5}\u{03B6}\u{03B7}\u{03B8}\u{03B9}\u{03BA}\u{03BB}\u{03BC}\u{03BD}\u{03BE}\u{03BF}\u{03C0}\u{03C1}\u{03C2}\u{03C3}\u{03C4}\u{03C5}\u{03C6}\u{03C7}\u{03C8}\u{03C9}\u{03CA}\u{03CB}\u{03CC}\u{03CD}\u{03CE}?',
};

const Map<String, String> _charsetByLanguage = {
  'ru': 'windows-1251', 'uk': 'windows-1251', 'bg': 'windows-1251', 'be': 'windows-1251',
  'mk': 'windows-1251', 'sr': 'windows-1251',
  'pl': 'windows-1250', 'cs': 'windows-1250', 'sk': 'windows-1250', 'hu': 'windows-1250',
  'ro': 'windows-1250', 'hr': 'windows-1250', 'sl': 'windows-1250', 'bs': 'windows-1250', 'sq': 'windows-1250',
  'tr': 'windows-1254', 'he': 'windows-1255', 'yi': 'windows-1255',
  'ar': 'windows-1256', 'fa': 'windows-1256', 'ur': 'windows-1256',
  'el': 'windows-1253', 'ko': 'windows-1252', 'zh': 'windows-1252', 'ja': 'windows-1252',
  'rus': 'windows-1251', 'ukr': 'windows-1251', 'bul': 'windows-1251',
  'pol': 'windows-1250', 'ces': 'windows-1250', 'cze': 'windows-1250', 'slk': 'windows-1250',
  'hun': 'windows-1250', 'ron': 'windows-1250', 'rum': 'windows-1250', 'tur': 'windows-1254',
  'heb': 'windows-1255', 'ara': 'windows-1256', 'per': 'windows-1256', 'fas': 'windows-1256',
  'urd': 'windows-1256', 'ell': 'windows-1253', 'gre': 'windows-1253',
};

String? charsetForLanguage(String? hint) {
  final code = (hint ?? '').trim().toLowerCase().split(RegExp(r'[-_]')).first;
  if (code.isEmpty) return null;
  return _charsetByLanguage[code];
}

String _decodeCodepage(Uint8List bytes, String codepage) {
  final table = _codepageHigh[codepage] ?? _codepageHigh['windows-1252']!;
  final runes = <int>[];
  for (final byte in bytes) {
    if (byte < 0x80) {
      runes.add(byte);
    } else {
      final index = byte - 0x80;
      runes.add(index < table.runes.length ? table.runes.elementAt(index) : 0xFFFD);
    }
  }
  return String.fromCharCodes(runes);
}

String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
  final runes = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final unit = littleEndian ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1];
    if (unit >= 0xD800 && unit <= 0xDBFF && i + 3 < bytes.length) {
      final next = littleEndian ? bytes[i + 2] | (bytes[i + 3] << 8) : (bytes[i + 2] << 8) | bytes[i + 3];
      if (next >= 0xDC00 && next <= 0xDFFF) {
        runes.add(0x10000 + ((unit - 0xD800) << 10) + (next - 0xDC00));
        i += 2;
        continue;
      }
    }
    runes.add(unit);
  }
  return String.fromCharCodes(runes);
}

String? _sniffUtf16(Uint8List bytes) {
  final length = bytes.length < 512 ? bytes.length : 512;
  if (length < 8) return null;
  var oddZeros = 0;
  var evenZeros = 0;
  for (var i = 0; i < length; i++) {
    if (bytes[i] == 0) {
      if (i % 2 == 0) {
        evenZeros++;
      } else {
        oddZeros++;
      }
    }
  }
  final pairs = length / 2;
  if (oddZeros > pairs * 0.3 && evenZeros < pairs * 0.05) return 'utf-16le';
  if (evenZeros > pairs * 0.3 && oddZeros < pairs * 0.05) return 'utf-16be';
  return null;
}

String? _sniffMetaCharset(Uint8List bytes) {
  final head = _decodeCodepage(Uint8List.sublistView(bytes, 0, bytes.length < 2048 ? bytes.length : 2048), 'windows-1252');
  final meta = RegExp(r'charset\s*=\s*["' "'" r']?\s*([a-z0-9._:-]+)', caseSensitive: false).firstMatch(head);
  if (meta != null) return meta.group(1)!.toLowerCase();
  final xml = RegExp(r'encoding\s*=\s*["' "'" r']([a-z0-9._:-]+)["' "'" r']', caseSensitive: false).firstMatch(head);
  return xml?.group(1)?.toLowerCase();
}

/// Decodes subtitle bytes into text. UTF-8 wins whenever the bytes are valid
/// UTF-8; otherwise the language hint chooses the codepage.
String decodeSubtitleBytes(List<int> raw, {String? languageHint}) {
  if (raw.isEmpty) return '';
  final bytes = raw is Uint8List ? raw : Uint8List.fromList(raw);
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
    return utf8.decode(Uint8List.sublistView(bytes, 3), allowMalformed: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _decodeUtf16(Uint8List.sublistView(bytes, 2), littleEndian: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _decodeUtf16(Uint8List.sublistView(bytes, 2), littleEndian: false);
  }
  final utf16 = _sniffUtf16(bytes);
  if (utf16 == 'utf-16le') return _decodeUtf16(bytes, littleEndian: true);
  if (utf16 == 'utf-16be') return _decodeUtf16(bytes, littleEndian: false);
  try {
    return utf8.decode(bytes);
  } on FormatException {
    final codepage = charsetForLanguage(languageHint) ?? _sniffMetaCharset(bytes) ?? 'windows-1252';
    return _decodeCodepage(bytes, codepage);
  }
}

int? parseSubtitleTimestampMs(String raw) {
  final cleaned = raw.trim().replaceAll(',', '.');
  final match = RegExp(r'^(?:(\d{1,2}):)?(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?$').firstMatch(cleaned);
  if (match == null) return null;
  final hours = int.tryParse(match.group(1) ?? '') ?? 0;
  final minutes = int.tryParse(match.group(2)!) ?? 0;
  final seconds = int.tryParse(match.group(3)!) ?? 0;
  final millis = int.parse((match.group(4) ?? '0').padRight(3, '0'));
  return ((hours * 3600) + (minutes * 60) + seconds) * 1000 + millis;
}

String formatVttTimestamp(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final hours = clamped ~/ 3600000;
  final minutes = (clamped % 3600000) ~/ 60000;
  final seconds = (clamped % 60000) ~/ 1000;
  final millis = clamped % 1000;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(seconds)}.${millis.toString().padLeft(3, '0')}';
}

final RegExp _rtlChar = RegExp(r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');

String isolateRtlText(String text) {
  if (text.isEmpty || text.contains('\u2068') || !_rtlChar.hasMatch(text)) return text;
  return '\u2068$text\u2069';
}

/// Shifts WebVTT/SRT cue timestamps by [offsetSeconds] and normalises SRT/ASS
/// dialogue into valid HTML5 WEBVTT content.
String convertToWebVtt(String rawContent, {double offsetSeconds = 0}) {
  final offsetMs = (offsetSeconds * 1000).round();
  final normalized = rawContent.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
  if (normalized.isEmpty) return 'WEBVTT\n\n';

  if (RegExp(r'\[Events\]', caseSensitive: false).hasMatch(normalized) &&
      RegExp(r'^Dialogue:', multiLine: true).hasMatch(normalized)) {
    final cues = <String>['WEBVTT', ''];
    for (final line in normalized.split('\n')) {
      if (!line.startsWith('Dialogue:')) continue;
      final parts = line.substring('Dialogue:'.length).split(',');
      if (parts.length < 10) continue;
      final startMs = parseSubtitleTimestampMs(parts[1]);
      final endMs = parseSubtitleTimestampMs(parts[2]);
      if (startMs == null || endMs == null) continue;
      final text = parts.sublist(9).join(',').replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll(RegExp(r'\\N', caseSensitive: false), '\n').trim();
      if (text.isEmpty) continue;
      cues
        ..add('${formatVttTimestamp(startMs + offsetMs)} --> ${formatVttTimestamp(endMs + offsetMs)}')
        ..add(isolateRtlText(text))
        ..add('');
    }
    return cues.join('\n');
  }

  final lines = normalized.split('\n');
  final output = <String>['WEBVTT', ''];
  final startIndex = RegExp(r'^WEBVTT\b', caseSensitive: false).hasMatch(lines.first) ? 1 : 0;
  for (var i = startIndex; i < lines.length; i++) {
    final line = lines[i];
    if (RegExp(r'^\d+$').hasMatch(line.trim()) && i + 1 < lines.length && lines[i + 1].contains('-->')) continue;
    if (line.contains('-->')) {
      final split = line.split('-->');
      final rawStart = split.first;
      final restParts = split.skip(1).join('-->').trim().split(RegExp(r'\s+'));
      final rawEnd = restParts.isNotEmpty ? restParts.first : '';
      final cueSettings = restParts.length > 1 ? restParts.sublist(1).join(' ') : '';
      final startMs = parseSubtitleTimestampMs(rawStart);
      final endMs = parseSubtitleTimestampMs(rawEnd);
      if (startMs != null && endMs != null) {
        final header = '${formatVttTimestamp(startMs + offsetMs)} --> ${formatVttTimestamp(endMs + offsetMs)}';
        output.add(cueSettings.isEmpty ? header : '$header $cueSettings');
        continue;
      }
    }
    final structural = line.isEmpty ||
        RegExp(r'^WEBVTT\b', caseSensitive: false).hasMatch(line) ||
        RegExp(r'^\d+$').hasMatch(line.trim());
    output.add(structural ? line : isolateRtlText(line));
  }
  return output.join('\n');
}

/// One parsed subtitle cue (milliseconds).
class SubtitleCue {
  final int startMs;
  final int endMs;
  final String text;

  const SubtitleCue({required this.startMs, required this.endMs, required this.text});
}

/// Parses WebVTT/SRT/ASS text into cues for the in-player subtitle overlay.
List<SubtitleCue> parseSubtitleCues(String rawContent) {
  final vtt = convertToWebVtt(rawContent);
  final cues = <SubtitleCue>[];
  final blocks = vtt.split(RegExp(r'\n\s*\n'));
  for (final block in blocks) {
    final lines = block.split('\n').where((line) => line.trim().isNotEmpty).toList();
    if (lines.isEmpty) continue;
    final timingIndex = lines.indexWhere((line) => line.contains('-->'));
    if (timingIndex < 0) continue;
    final timing = lines[timingIndex];
    final parts = timing.split('-->');
    if (parts.length < 2) continue;
    final startMs = parseSubtitleTimestampMs(parts.first);
    final endParts = parts[1].trim().split(RegExp(r'\s+'));
    final endMs = parseSubtitleTimestampMs(endParts.first);
    if (startMs == null || endMs == null) continue;
    final text = lines.sublist(timingIndex + 1).join('\n').replaceAll(RegExp(r'<[^>]+>'), '').trim();
    if (text.isEmpty) continue;
    cues.add(SubtitleCue(startMs: startMs, endMs: endMs, text: text));
  }
  cues.sort((a, b) => a.startMs.compareTo(b.startMs));
  return cues;
}

const Map<String, String> _languageNames = {
  'en': 'English', 'eng': 'English', 'hi': 'Hindi', 'hin': 'Hindi', 'ja': 'Japanese', 'jpn': 'Japanese',
  'es': 'Spanish', 'spa': 'Spanish', 'fr': 'French', 'fra': 'French', 'fre': 'French',
  'de': 'German', 'deu': 'German', 'ger': 'German', 'it': 'Italian', 'ita': 'Italian',
  'pt': 'Portuguese', 'por': 'Portuguese', 'ru': 'Russian', 'rus': 'Russian', 'ko': 'Korean', 'kor': 'Korean',
  'zh': 'Chinese', 'zho': 'Chinese', 'chi': 'Chinese', 'ar': 'Arabic', 'ara': 'Arabic',
  'ta': 'Tamil', 'tam': 'Tamil', 'te': 'Telugu', 'tel': 'Telugu', 'kn': 'Kannada', 'kan': 'Kannada',
  'ml': 'Malayalam', 'mal': 'Malayalam', 'bn': 'Bengali', 'ben': 'Bengali', 'pa': 'Punjabi', 'pan': 'Punjabi',
  'mr': 'Marathi', 'mar': 'Marathi', 'gu': 'Gujarati', 'guj': 'Gujarati', 'ur': 'Urdu', 'urd': 'Urdu',
  'fa': 'Persian', 'fas': 'Persian', 'per': 'Persian', 'vi': 'Vietnamese', 'vie': 'Vietnamese',
  'th': 'Thai', 'tha': 'Thai', 'id': 'Indonesian', 'ind': 'Indonesian', 'ms': 'Malay', 'msa': 'Malay', 'may': 'Malay',
  'fil': 'Filipino', 'tgl': 'Tagalog', 'pl': 'Polish', 'pol': 'Polish', 'tr': 'Turkish', 'tur': 'Turkish',
  'uk': 'Ukrainian', 'ukr': 'Ukrainian', 'nl': 'Dutch', 'nld': 'Dutch', 'dut': 'Dutch',
  'sv': 'Swedish', 'swe': 'Swedish', 'no': 'Norwegian', 'nor': 'Norwegian', 'da': 'Danish', 'dan': 'Danish',
  'fi': 'Finnish', 'fin': 'Finnish', 'el': 'Greek', 'ell': 'Greek', 'gre': 'Greek',
  'cs': 'Czech', 'ces': 'Czech', 'cze': 'Czech', 'hu': 'Hungarian', 'hun': 'Hungarian',
  'ro': 'Romanian', 'ron': 'Romanian', 'rum': 'Romanian', 'he': 'Hebrew', 'heb': 'Hebrew',
};

String? resolveLanguageName(String? code) {
  if (code == null) return null;
  final clean = code.trim().toLowerCase();
  if (clean.isEmpty || clean == 'und' || clean == 'unknown') return null;
  return _languageNames[clean];
}

String formatAudioCodec(String? codec, [int? channels]) {
  if ((codec ?? '').isEmpty && channels == null) return '';
  final c = (codec ?? '').trim().toLowerCase();
  var name = '';
  if (c.contains('mp4a') || c.contains('aac')) {
    name = 'AAC';
  } else if (c.contains('eac3') || c.contains('ec-3')) {
    name = 'E-AC-3 (Dolby Digital+)';
  } else if (c.contains('ac-3') || c.contains('ac3')) {
    name = 'AC-3 (Dolby Digital)';
  } else if (c.contains('dts')) {
    name = 'DTS';
  } else if (c.contains('truehd') || c.contains('mlp')) {
    name = 'TrueHD';
  } else if (c.contains('opus')) {
    name = 'Opus';
  } else if (c.contains('flac')) {
    name = 'FLAC';
  } else if (c.contains('vorb')) {
    name = 'Vorbis';
  } else if (c.contains('mp3')) {
    name = 'MP3';
  } else if (c.isNotEmpty) {
    name = c.toUpperCase();
  }
  final chan = switch (channels) {
    1 => 'Mono',
    2 => 'Stereo',
    6 => '5.1',
    8 => '7.1',
    _ => '',
  };
  if (name.isNotEmpty && chan.isNotEmpty) return '$name · $chan';
  return name.isNotEmpty ? name : chan;
}

String formatSubtitleCodec(String? codec) {
  if (codec == null || codec.isEmpty) return 'Subtitle';
  final c = codec.trim().toLowerCase();
  if (c.contains('pgs') || c.contains('bd_sub')) return 'PGS';
  if (c.contains('vobsub') || c.contains('dvd') || c == 'spu') return 'VobSub';
  if (c.contains('vtt')) return 'WebVTT';
  if (c.contains('ssa') || c.contains('ass')) return 'ASS/SSA';
  if (c.contains('srt') || c.contains('subrip') || c == 'subt') return 'SRT';
  return codec.toUpperCase();
}
