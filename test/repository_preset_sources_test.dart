import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/repository_hub.dart';

void main() {
  group('Optional open repository presets', () {
    test('movie presets use published free VOD playlists', () {
      final sources = RepositoryStore.builtInSources(RepositoryKind.movies);
      expect(sources, hasLength(4));
      expect(sources.every((source) => source.url.startsWith('https://')), isTrue);
      expect(sources.map((source) => source.id), containsAll([
        'preset_legal_free_movies',
        'preset_legal_free_series',
        'preset_nexonic_movies',
        'preset_nexonic_series',
      ]));
    });

    test('manga preset uses MangaDex public catalogue API', () {
      final sources = RepositoryStore.builtInSources(RepositoryKind.manga);
      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://api.mangadex.org/manga');
      expect(sources.single.kind, RepositoryKind.manga);
    });
  });
}
