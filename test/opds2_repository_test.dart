import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/repository_hub.dart';

void main() {
  group('OPDS 2.0 publication normalization', () {
    test('uses metadata title, resolves cover and self links', () {
      final value = normalizeOpds2Publication({
        'metadata': {
          'title': 'A sample manga',
          'description': 'A short description',
          'language': 'ar',
        },
        'links': [
          {'rel': 'cover', 'href': '../covers/sample.jpg'},
          {'rel': 'self', 'href': 'publications/sample.json'},
        ],
      }, Uri.parse('https://catalog.example.org/opds/feed.json'));

      expect(value['title'], 'A sample manga');
      expect(value['poster'], 'https://catalog.example.org/covers/sample.jpg');
      expect(value['pageUrl'],
          'https://catalog.example.org/opds/publications/sample.json');
      expect(value['description'], 'A short description');
      expect(value['language'], 'ar');
    });

    test('converts reading order to resolved chapter entries', () {
      final value = normalizeOpds2Publication({
        'metadata': {'title': 'Collected edition'},
        'readingOrder': [
          {'title': 'Chapter 1', 'href': 'chapters/1.xhtml'},
          {'title': 'Chapter 2', 'href': '/chapters/2.xhtml'},
          {'title': 'Unsafe', 'href': 'javascript:alert(1)'},
        ],
      }, Uri.parse('https://catalog.example.org/books/edition.json'));

      final item = RepoItem.fromMap(value, RepositoryKind.manga);
      expect(item.title, 'Collected edition');
      expect(item.chapters, hasLength(2));
      expect(item.chapters.first.url,
          'https://catalog.example.org/books/chapters/1.xhtml');
      expect(item.chapters.last.url,
          'https://catalog.example.org/chapters/2.xhtml');
    });

    test('does not keep unsafe image or navigation links', () {
      final value = normalizeOpds2Publication({
        'metadata': {'title': 'Unsafe links'},
        'links': [
          {'rel': 'image', 'href': 'javascript:alert(1)'},
          {'rel': 'self', 'href': 'file:///etc/passwd'},
        ],
      }, Uri.parse('https://catalog.example.org/feed.json'));

      expect(value['poster'], isNull);
      expect(value['pageUrl'], isNull);
    });
  });
}
