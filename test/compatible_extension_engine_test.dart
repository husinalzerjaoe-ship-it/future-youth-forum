import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/compatible_extension_engine.dart';

void main() {
  group('CompatibleProviderCatalog', () {
    test('recognizes the data-only provider manifest', () {
      expect(CompatibleProviderCatalog.isManifest({
        'loveverseProviderVersion': 1,
        'providers': [{'id': 'one', 'catalogUrl': 'https://example.org/list.json'}],
      }), isTrue);
    });

    test('rejects executable or unsafe provider URLs', () {
      final providers = CompatibleProviderCatalog.providers({
        'loveverseProviderVersion': 1,
        'providers': [
          {'id': 'ok', 'catalogUrl': 'https://example.org/list.json'},
          {'id': 'bad', 'catalogUrl': 'javascript:alert(1)'},
          {'id': 'bad2', 'catalogUrl': 'file:///etc/passwd'},
        ],
      });
      expect(providers, hasLength(1));
      expect(providers.single['id'], 'ok');
    });

    test('resolves relative catalog URLs against manifest', () {
      final uri = CompatibleProviderCatalog.catalogUri(
        Uri.parse('https://example.org/extensions/index.json'),
        {'catalogUrl': '../api/catalog.json'},
      );
      expect(uri.toString(), 'https://example.org/api/catalog.json');
    });

    test('normalizes supported catalog payload shapes', () {
      final items = CompatibleProviderCatalog.parseItems({
        'items': [
          {'title': 'Film A', 'url': 'https://example.org/a.mp4'},
          {'name': 'Series B'},
          {'description': 'missing title'},
        ],
      });
      expect(items, hasLength(2));
      expect(items.first['title'], 'Film A');
    });

    test('parses CloudStream repo.json and resolves plugin list URLs', () {
      final manifest = CloudStreamRepositoryManifest.parse({
        'name': '3rabi عربي',
        'manifestVersion': 1,
        'pluginLists': ['../builds/plugins.json'],
      }, Uri.parse('https://example.org/repo/repo.json'));
      expect(manifest, isNotNull);
      expect(manifest!.name, '3rabi عربي');
      expect(manifest.pluginLists.single.toString(),
          'https://example.org/builds/plugins.json');
    });

    test('parses CloudStream plugin metadata and filters disabled plugins at use time', () {
      final plugins = CloudStreamPluginInfo.parseList([
        {
          'name': 'Anime3rb',
          'internalName': 'Anim3rb',
          'url': 'builds/Anim3rb.cs3',
          'status': 1,
          'version': 2,
          'language': 'ar',
          'tvTypes': ['Anime', 'TvSeries'],
          'fileHash': 'sha256-test',
        },
        {'name': 'Disabled', 'url': 'disabled.cs3', 'status': 0},
        {'name': 'Unsafe', 'url': 'javascript:alert(1)', 'status': 1},
      ], Uri.parse('https://example.org/repo/plugins.json'));
      expect(plugins, hasLength(2));
      expect(plugins.first.name, 'Anime3rb');
      expect(plugins.first.url,
          'https://example.org/repo/builds/Anim3rb.cs3');
      expect(plugins.first.isEnabled, isTrue);
      expect(plugins.last.isEnabled, isFalse);
    });
  });
}
