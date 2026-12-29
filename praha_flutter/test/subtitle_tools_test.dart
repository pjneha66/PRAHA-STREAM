import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/subtitle_tools.dart';

void main() {
  test('convertToWebVtt shifts SRT timestamps and keeps cue text', () {
    const srt = '1\r\n00:00:01,000 --> 00:00:03,500\r\nHello there\r\n\r\n2\r\n00:00:04,000 --> 00:00:05,000\r\nSecond line\r\n';
    final vtt = convertToWebVtt(srt, offsetSeconds: 1.5);
    expect(vtt.startsWith('WEBVTT'), isTrue);
    expect(vtt, contains('00:00:02.500 --> 00:00:05.000'));
    expect(vtt, contains('00:00:05.500 --> 00:00:06.500'));
    expect(vtt, isNot(contains('\n1\n')));
    expect(vtt, contains('Hello there'));
  });

  test('convertToWebVtt converts ASS Dialogue lines and strips override tags', () {
    const ass = '[Events]\nDialogue: 0,0:00:05.00,0:00:08.50,Default,,0,0,0,,{\\an8}Hi there\\Nnext line\n';
    final vtt = convertToWebVtt(ass);
    expect(vtt, contains('00:00:05.000 --> 00:00:08.500'));
    expect(vtt, contains('Hi there\nnext line'));
    expect(vtt, isNot(contains('{\\an8}')));
  });

  test('parseSubtitleCues reads VTT cues with tags stripped', () {
    const vtt = 'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\n<v Speaker>Hello</v>\n\n00:00:03.000 --> 00:00:04.000\nBye\n';
    final cues = parseSubtitleCues(vtt);
    expect(cues, hasLength(2));
    expect(cues.first.startMs, 1000);
    expect(cues.first.text, 'Hello');
    expect(cues.last.text, 'Bye');
  });

  test('decodeSubtitleBytes honours BOM, UTF-8 and the windows-1251 language hint', () {
    final utf8Bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('Привет')]);
    expect(decodeSubtitleBytes(utf8Bytes, languageHint: 'ru'), 'Привет');
    final cp1251 = Uint8List.fromList([0xCF, 0xF0, 0xE8, 0xE2, 0xE5, 0xF2]);
    expect(decodeSubtitleBytes(cp1251, languageHint: 'ru'), 'Привет');
    final utf16 = Uint8List.fromList([0xFF, 0xFE, 0x1F, 0x04, 0x40, 0x04]);
    expect(decodeSubtitleBytes(utf16), 'Пр');
  });

  test('language names, audio codecs and subtitle codecs match the reference', () {
    expect(resolveLanguageName('en'), 'English');
    expect(resolveLanguageName('ger'), 'German');
    expect(resolveLanguageName('und'), isNull);
    expect(formatAudioCodec('mp4a.40.2', 2), 'AAC · Stereo');
    expect(formatAudioCodec('ec-3', 6), 'E-AC-3 (Dolby Digital+) · 5.1');
    expect(formatAudioCodec(null, 8), '7.1');
    expect(formatSubtitleCodec('subrip'), 'SRT');
    expect(formatSubtitleCodec('hdmv_pgs_subtitle'), 'PGS');
    expect(formatSubtitleCodec(null), 'Subtitle');
  });

  test('isolateRtlText wraps RTL text once', () {
    const hebrew = 'שלום';
    final wrapped = isolateRtlText(hebrew);
    expect(wrapped, '\u2068$hebrew\u2069');
    expect(isolateRtlText(wrapped), wrapped);
    expect(isolateRtlText('plain'), 'plain');
  });
}
