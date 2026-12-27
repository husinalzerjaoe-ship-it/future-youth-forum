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


/// Parsed CloudStream repository metadata. This reads repo.json/plugins.json
/// only; it never downloads or executes .cs3 binaries.
class CloudStreamRepositoryManifest {
  const CloudStreamRepositoryManifest({
    required this.name,
    required this.description,
    required this.iconUrl,
    required this.pluginLists,
  });

  final String name;
  final String description;
  final String iconUrl;
  final List<Uri> pluginLists;

  static CloudStreamRepositoryManifest? parse(dynamic value, Uri manifestUri) {
    if (value is! Map || value['manifestVersion'] != 1 ||
        value['pluginLists'] is! List) return null;
    final lists = <Uri>[];
    for (final raw in value['pluginLists'] as List) {
      final text = raw is String
          ? raw
          : raw is Map ? (raw['url'] ?? raw['list'] ?? '').toString() : '';
      final uri = _resolveHttp(manifestUri, text);
      if (uri != null) lists.add(uri);
    }
    return CloudStreamRepositoryManifest(
      name: (value['name'] ?? 'CloudStream repository').toString(),
      description: (value['description'] ?? '').toString(),
      iconUrl: _resolveHttp(manifestUri, (value['iconUrl'] ?? '').toString())?.toString() ?? '',
      pluginLists: lists,
    );
  }

  static Uri? _resolveHttp(Uri base, String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    final resolved = base.resolveUri(parsed);
    if ((resolved.scheme != 'https' && resolved.scheme != 'http') ||
        resolved.host.isEmpty) return null;
    return resolved;
  }
}

class CloudStreamPluginInfo {
  const CloudStreamPluginInfo({
    required this.name,
    required this.internalName,
    required this.url,
    required this.iconUrl,
    required this.description,
    required this.language,
    required this.version,
    required this.status,
    required this.fileHash,
    required this.tvTypes,
  });

  final String name, internalName, url, iconUrl, description, language, version, fileHash;
  final int status;
  final List<String> tvTypes;

  bool get isEnabled => status != 0;

  static List<CloudStreamPluginInfo> parseList(dynamic value, Uri listUri) {
    final raw = value is List
        ? value
        : value is Map
            ? (value['plugins'] ?? value['extensions'] ?? value['data'])
            : null;
    if (raw is! List) return const [];
    final out = <CloudStreamPluginInfo>[];
    for (final entry in raw.whereType<Map>()) {
      final item = Map<String, dynamic>.from(entry);
      final pluginUrl = _resolve(listUri, (item['url'] ?? item['file'] ??
          item['pluginUrl'] ?? item['download'] ?? '').toString());
      if (pluginUrl == null) continue;
      final status = int.tryParse((item['status'] ?? 1).toString()) ?? 0;
      final types = item['tvTypes'] is List
          ? (item['tvTypes'] as List).map((e) => e.toString()).toList()
          : const <String>[];
      final icon = _resolve(listUri, (item['iconUrl'] ?? item['icon'] ?? '').toString())?.toString() ?? '';
      out.add(CloudStreamPluginInfo(
        name: (item['name'] ?? item['id'] ?? 'CloudStream extension').toString(),
        internalName: (item['internalName'] ?? item['id'] ?? '').toString(),
        url: pluginUrl.toString(),
        iconUrl: icon,
        description: (item['description'] ?? '').toString(),
        language: (item['language'] ?? item['lang'] ?? 'unknown').toString(),
        version: (item['version'] ?? item['versionName'] ?? '').toString(),
        status: status,
        fileHash: (item['fileHash'] ?? '').toString(),
        tvTypes: types,
      ));
    }
    return out;
  }

  static Uri? _resolve(Uri base, String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    final uri = base.resolveUri(parsed);
    if ((uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) return null;
    return uri;
  }
}
