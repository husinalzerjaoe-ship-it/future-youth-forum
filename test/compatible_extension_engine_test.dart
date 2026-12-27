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
  });
}
