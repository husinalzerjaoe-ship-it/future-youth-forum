import 'dart:convert';

/// A data-only provider format for LoveVerse. It intentionally does not load
/// executable Kotlin/Dex/JAR/JavaScript extensions.
class CompatibleProviderCatalog {
  static bool isManifest(dynamic value) =>
      value is Map && value['loveverseProviderVersion'] == 1 &&
      value['providers'] is List;

  static List<Map<String, dynamic>> providers(dynamic value) {
    if (!isManifest(value)) return const [];
    return (value['providers'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => _validCatalogReference(e['catalogUrl']?.toString() ?? ''))
        .toList(growable: false);
  }

  static Uri? catalogUri(Uri manifestUri, Map<String, dynamic> provider) {
    final raw = (provider['catalogUrl'] ?? '').toString();
    if (!_validCatalogReference(raw)) return null;
    final resolved = manifestUri.resolve(raw.trim());
    if (!_validHttp(resolved.toString())) return null;
    return resolved;
  }

  static List<Map<String, dynamic>> parseItems(dynamic payload) {
    final raw = payload is List
        ? payload
        : payload is Map
            ? (payload['items'] ?? payload['results'] ?? payload['catalog'])
            : null;
    if (raw is! List) return const [];
    return raw.whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => (e['title'] ?? e['name'] ?? '').toString().trim().isNotEmpty)
        .toList(growable: false);
  }

  static bool _validCatalogReference(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return false;
    final uri = Uri.tryParse(raw);
    if (uri == null) return false;
    // Absolute URLs must be HTTP(S); relative paths are resolved against the
    // trusted manifest URL and validated after resolution.
    if (uri.hasScheme) return _validHttp(raw);
    return true;
  }

  static bool _validHttp(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static const formatExample = <String, dynamic>{
    'loveverseProviderVersion': 1,
    'name': 'My provider collection',
    'providers': [
      {
        'id': 'provider-id',
        'name': 'Provider name',
        'catalogUrl': 'https://example.org/api/catalog.json'
      }
    ]
  };

  static String encodeExample() => const JsonEncoder.withIndent('  ').convert(formatExample);
}
