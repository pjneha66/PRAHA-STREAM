import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/manga_engines.dart';

void main() {
  test('chapterNumberOf reads the number out of a chapter label or link', () {
    expect(chapterNumberOf('Chapter 12.5'), 12.5);
    expect(chapterNumberOf('Ch. 4'), 4);
    expect(chapterNumberOf('Vol.2 Ch.7'), 7);
    expect(chapterNumberOf('One shot', '/read/x/chapter-33'), 33);
    expect(chapterNumberOf('Nothing'), isNull);
  });

  test('unpackJs decodes a Dean Edwards packed payload', () {
    final unpacked = unpackJs("eval(function(p,a,c,k,e,d){}('0 1',10,2,'pix|ok'.split('|')))");
    expect(unpacked, 'pix ok');
    expect(unpackJs('not packed'), isNull);
  });

  test('themesiaPagesFromHtml reads ts_reader sources and falls back to images', () {
    final blob = '<html><script>ts_reader.run({"sources":[{"images":["https://cdn.example/1.jpg","/2.jpg"]}]});</script></html>';
    expect(MangaEngines.themesiaPagesFromHtml(blob, 'https://site.example/manga/x/ch/1'), [
      'https://cdn.example/1.jpg',
      'https://site.example/2.jpg',
    ]);
    final plain = '<div id="readerarea"><img src="https://cdn.example/a.jpg"><img src="https://cdn.example/b.png"></div>';
    expect(MangaEngines.themesiaPagesFromHtml(plain, 'https://site.example'), [
      'https://cdn.example/a.jpg',
      'https://cdn.example/b.png',
    ]);
  });

  test('foOlSlidePagesFromHtml reads the reader’s var pages', () {
    final html = '<script>var pages = ["https://img.example/1.jpg","https://img.example/2.jpg"];</script>';
    expect(MangaEngines.foOlSlidePagesFromHtml(html, 'https://site.example'), [
      'https://img.example/1.jpg',
      'https://img.example/2.jpg',
    ]);
  });

  test('mangaKatanaPagesFromHtml reads the named image list', () {
    final html = "<script>var imgs = ['https://img.example/1.jpg','https://img.example/2.jpg']; el.attr('data-src', imgs[i]);</script>";
    expect(MangaEngines.mangaKatanaPagesFromHtml(html, 'https://mangakatana.com/manga/x.1'), [
      'https://img.example/1.jpg',
      'https://img.example/2.jpg',
    ]);
  });

  test('MangaHub helpers read the token, the data source key and the page list', () {
    expect(mangaHubAccess('a=b; mhub_access=abc123; path=/'), 'abc123');
    final bundle = 'domain:"mangahub.us",premium:false,dataSourceKey:"abc123xyz"';
    expect(mangaHubDataSourceKey(bundle, 'https://www.mangahub.us'), 'abc123xyz');
    expect(
      mangaHubPageUrls('{"p":"/s/1/","i":["1.jpg","2.jpg"]}'),
      ['https://imgx.mghcdn.com/s/1/1.jpg', 'https://imgx.mghcdn.com/s/1/2.jpg'],
    );
    expect(mangaHubPageUrls('not json'), isEmpty);
  });

  test('sealedParts splits an enc:v1 list and rejects anything else', () {
    expect(sealedParts('enc:v1:key:iv:tag:data'), ['enc', 'v1', 'key', 'iv', 'tag', 'data']);
    expect(sealedParts('plain'), isNull);
    expect(base64UrlBytes('aGk').toList(), [104, 105]);
  });

  test('protobuf reads varints, length-delimited fields and strings', () {
    // field 1 varint 150 → 08 96 01 ; field 2 "hi" → 12 02 68 69
    final fields = pbRead(Uint8List.fromList([0x08, 0x96, 0x01, 0x12, 0x02, 0x68, 0x69]));
    expect(pbNumber(fields, 1), 150);
    expect(pbString(fields, 2), 'hi');
    expect(pbAll(fields, 2), hasLength(1));
    expect(pbOne(fields, 1)?.v, 150);
  });

  test('parseMangaPlusChapters numbers chapters and skips paid ones', () {
    void varint(List<int> out, int value) {
      var rest = value & 0xffffffff;
      while (rest >= 0x80) {
        out.add((rest & 0x7f) | 0x80);
        rest >>= 7;
      }
      out.add(rest);
    }

    List<int> field(int n, List<int> bytes) {
      final out = <int>[];
      varint(out, (n << 3) | 2);
      varint(out, bytes.length);
      out.addAll(bytes);
      return out;
    }

    List<int> varintField(int n, int value) {
      final out = <int>[];
      varint(out, (n << 3) | 0);
      varint(out, value);
      return out;
    }

    final chapter = [
      ...varintField(2, 77),
      ...field(3, 'Chapter #3'.codeUnits),
    ];
    final paid = [
      ...varintField(2, 78),
      ...field(3, '#4'.codeUnits),
      ...varintField(16, 2),
    ];
    final outer = Uint8List.fromList([
      ...field(38, chapter),
      ...field(38, paid),
    ]);
    final chapters = parseMangaPlusChapters(pbRead(outer), 'https://mangaplus.shueisha.co.jp');
    expect(chapters, hasLength(1));
    expect(chapters.first.url, 'https://mangaplus.shueisha.co.jp/viewer/77');
    expect(chapters.first.title, 'Chapter 3');
  });
}
