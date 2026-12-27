import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/repository_hub.dart';

void main() {
  group('MangaDex URL routing', () {
    test('extracts manga title UUIDs from MangaDex title URLs', () {
      expect(
        RepositoryStore.mangaDexMangaIdFromUrl(
          'https://mangadex.org/title/01234567-89ab-cdef-0123-456789abcdef/sample'),
        '01234567-89ab-cdef-0123-456789abcdef');
    });

    test('rejects unrelated manga URLs', () {
      expect(RepositoryStore.mangaDexMangaIdFromUrl(
        'https://example.org/title/01234567-89ab-cdef-0123-456789abcdef'), isNull);
    });

    test('extracts chapter UUID from the official At-Home endpoint', () {
      expect(RepositoryStore.mangaDexChapterIdFromUrl(
        'https://api.mangadex.org/at-home/server/01234567-89ab-cdef-0123-456789abcdef'),
        '01234567-89ab-cdef-0123-456789abcdef');
    });

    test('rejects unrelated chapter endpoints', () {
      expect(RepositoryStore.mangaDexChapterIdFromUrl(
        'https://example.org/at-home/server/01234567-89ab-cdef-0123-456789abcdef'), isNull);
    });
  });
}
