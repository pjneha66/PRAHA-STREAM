import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:praha_stream/services/epub_service.dart';

Uint8List _buildEpub() {
  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('mimetype', 'application/epub+zip');
  add('META-INF/container.xml', '<?xml version="1.0"?><container><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>');
  add('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">
  <metadata><dc:title>Test Book</dc:title><dc:creator>Ada Writer</dc:creator><dc:description>&lt;p&gt;A sample&lt;/p&gt;</dc:description></metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="chapter2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>
''');
  add('OEBPS/nav.xhtml', '<html><body><nav><ol><li><a href="chapter1.xhtml">Opening</a></li></ol></nav></body></html>');
  add('OEBPS/chapter1.xhtml', '<html><body><h1>Chapter One</h1><p>Hello epub reader.</p><p>Second paragraph.</p></body></html>');
  add('OEBPS/chapter2.xhtml', '<html><body><p>Another chapter.</p></body></html>');
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('parseEpub reads metadata, spine and nav labels', () {
    final parsed = EpubService.parseEpub(_buildEpub(), fallbackName: 'fallback.epub');
    expect(parsed.title, 'Test Book');
    expect(parsed.author, 'Ada Writer');
    expect(parsed.description, 'A sample');
    expect(parsed.chapters, hasLength(2));
    expect(parsed.chapters.first.label, 'Opening');
    expect(parsed.chapters.last.label, 'Chapter 2');
    expect(parsed.chapters.first.href, 'OEBPS/chapter1.xhtml');
  });

  test('import, list, read and remove a kept book', () async {
    final dir = Directory.systemTemp.createTempSync('praha_epub_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final service = EpubService(directory: dir);
    final book = await service.importBytes(_buildEpub(), fallbackName: 'test.epub');
    expect(book.title, 'Test Book');
    expect((await service.listBooks()).single.id, book.id);
    final paragraphs = await service.chapterParagraphs(book, 0);
    expect(paragraphs, contains('Hello epub reader.'));
    expect(paragraphs, contains('Second paragraph.'));
    final second = await service.chapterParagraphs(book, 1);
    expect(second, contains('Another chapter.'));
    await service.removeBook(book.id);
    expect(await service.listBooks(), isEmpty);
  });

  test('a non-EPUB file is refused cleanly', () {
    expect(
      () => EpubService.parseEpub(Uint8List.fromList(utf8.encode('not a zip'))),
      throwsA(isA<EpubException>()),
    );
  });
}
