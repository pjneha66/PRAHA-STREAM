import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/player_extras.dart';

void main() {
  test('chapterMarks drops out-of-range and duplicate chapters', () {
    final marks = chapterMarks(const [
      PlayerChapter(title: 'One', start: 0),
      PlayerChapter(title: 'Dup', start: 0.2),
      PlayerChapter(title: 'Two', start: 60),
      PlayerChapter(title: 'End', start: 120),
    ], 120);
    expect(marks.map((mark) => mark.title), ['One', 'Two']);
    expect(marks[1].percent, 50);
  });

  test('chapterAt finds the current and next chapter', () {
    const chapters = [PlayerChapter(title: 'A', start: 0), PlayerChapter(title: 'B', start: 30)];
    final at10 = chapterAt(chapters, 10);
    expect(at10.current?.title, 'A');
    expect(at10.next?.title, 'B');
    expect(at10.index, 0);
    final at40 = chapterAt(chapters, 40);
    expect(at40.current?.title, 'B');
    expect(at40.next, isNull);
  });

  test('chaptersFromMpv reads rows and rejects bad ones', () {
    final chapters = chaptersFromMpv([
      {'title': ' Intro ', 'time': 4},
      {'time': 12.5},
      {'title': 'bad', 'time': -1},
    ]);
    expect(chapters, hasLength(2));
    expect(chapters.first.title, 'Intro');
    expect(chapters.last.title, 'Chapter');
  });

  test('subtitle delay steps by 0.1, clamps to 60 s and formats with a sign', () {
    expect(clampSubtitleDelay(1000), 60);
    expect(clampSubtitleDelay(double.nan), 0);
    expect(stepSubtitleDelay(0, 1), 0.1);
    expect(stepSubtitleDelay(-0.25, 1), -0.2);
    expect(formatSubtitleDelay(0.4), '+0.4 s');
    expect(formatSubtitleDelay(-1.2), '-1.2 s');
    expect(formatSubtitleDelay(0), '0.0 s');
  });

  test('subtitle style clamps and maps to mpv properties', () {
    final style = clampSubtitleStyle(const SubtitleStyle(fontSize: 200, borderSize: 12, background: 2, bold: true));
    expect(style.fontSize, 96);
    expect(style.borderSize, 8);
    expect(style.background, 1);
    final props = subtitleStyleProperties(const SubtitleStyle(overrideAss: true, background: 0.3));
    expect(props['sub-font-size'], '46');
    expect(props['sub-ass-override'], 'force');
    expect(props['sub-back-color'], endsWith('4D'));
    expect(subtitleStyleProperties(defaultSubtitleStyle)['sub-bold'], 'no');
  });

  test('refreshRateFor picks the smallest integer multiple', () {
    expect(refreshRateFor(23.976), 24);
    expect(refreshRateFor(25), 25);
    expect(refreshRateFor(59.94, supported: [60]), 60);
    expect(refreshRateFor(31, supported: [24, 25]), isNull);
    expect(formatRefreshMatch(23.976), '23.976 fps → 24 Hz');
  });

  test('shaderChain joins enabled shader paths', () {
    expect(shaderChain(const [], (file) => '/sh/$file'), isNull);
    expect(shaderChain(const ['sharpen-strong', 'sharpen'], (file) => '/sh/$file'), '/sh/sharpen.hook:/sh/sharpen-strong.hook');
  });
}
