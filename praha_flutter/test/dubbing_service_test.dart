import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/dubbing_service.dart';

void main() {
  test('parseDubCues reads SRT cues in order', () {
    final srt = '''
1
00:00:01,000 --> 00:00:03,500
Hello <i>there</i>

2
00:00:04,000 --> 00:00:06,000
Second line
continues here
''';
    final cues = DubbingService.parseDubCues(srt);
    expect(cues, hasLength(2));
    expect(cues.first.start, 1.0);
    expect(cues.first.end, 3.5);
    expect(cues.first.text, 'Hello there');
    expect(cues.last.text, 'Second line continues here');
  });

  test('parseDubCues reads ASS dialogue lines and drops drawing tags', () {
    const ass = '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:02.00,0:00:04.50,Default,,0,0,0,,{\\i1}Hi there{\\i0}\\Nsecond
''';
    final cues = DubbingService.parseDubCues(ass);
    expect(cues, hasLength(1));
    expect(cues.first.start, 2.0);
    expect(cues.first.end, 4.5);
    expect(cues.first.text, contains('Hi there'));
  });

  test('speechRate fits words into the cue and clamps 0.8–2', () {
    const short = DubCue(start: 0, end: 10, text: 'one word');
    expect(DubbingService.speechRate(short, 1), 0.8);
    const long = DubCue(start: 0, end: 0.2, text: 'one two three four five six seven eight nine ten');
    expect(DubbingService.speechRate(long, 1), 2.0);
  });

  test('decodeTranslation turns Google entities back into text', () {
    expect(DubbingService.decodeTranslation('It&#39;s &quot;fine&quot; &amp; d&#x27;accord'), 'It\'s "fine" & d\'accord');
  });
}
