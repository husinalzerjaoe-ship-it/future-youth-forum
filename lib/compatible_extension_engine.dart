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


class Anime3rbTitle {
  const Anime3rbTitle({required this.title,required this.url,this.poster='',this.latestEpisode=''});
  final String title,url,poster,latestEpisode;
}

class Anime3rbEpisode {
  const Anime3rbEpisode({required this.title,required this.url,this.number,this.poster=''});
  final String title,url,poster;
  final int? number;
}

class Anime3rbStream {
  const Anime3rbStream({required this.url,required this.label,this.quality=0});
  final String url,label;
  final int quality;
}

/// Clean-room HTML/JSON adapter for the publicly exposed Anime3rb pages.
/// It only parses pages and non-premium source entries already returned by
/// the site. It does not solve challenges or access subscription-only streams.
class Anime3rbAdapter {
  static const String site = 'https://anime3rb.com';
  static const String playerReferer = 'https://video.vid3rb.com/';
  static const String userAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  static bool matchesPlugin(String name, {String internalName = ''}) {
    final value = '${name.toLowerCase()} ${internalName.toLowerCase()}';
    return value.contains('anime3rb') || value.contains('anim3rb');
  }

  static String _clean(String value) => value
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _absolute(Uri base, String raw) {
    final value = raw.trim().replaceAll(r'\/', '/').replaceAll('&amp;', '&');
    if (value.isEmpty) return '';
    final parsed = Uri.tryParse(value);
    if (parsed == null) return '';
    final result = base.resolveUri(parsed);
    if ((result.scheme != 'https' && result.scheme != 'http') ||
        result.host.isEmpty || result.userInfo.isNotEmpty) return '';
    return result.toString();
  }

  static String? _attr(String tag, String name) {
    final pattern = RegExp(
      '(?:^|\\s)${RegExp.escape(name)}\\s*=\\s*["\\x27]([^"\\x27]*)["\\x27]',
      caseSensitive: false,
    );
    return pattern.firstMatch(tag)?.group(1);
  }

  static String _asciiDigits(String value) => value
      .replaceAll('٠', '0').replaceAll('١', '1').replaceAll('٢', '2')
      .replaceAll('٣', '3').replaceAll('٤', '4').replaceAll('٥', '5')
      .replaceAll('٦', '6').replaceAll('٧', '7').replaceAll('٨', '8')
      .replaceAll('٩', '9');
  static List<Anime3rbTitle> parseHome(String html, Uri base) {
    final out = <Anime3rbTitle>[];
    final seen = <String>{};
    final anchors = RegExp(r'<a\b[^>]*>.*?</a>', caseSensitive: false, dotAll: true);
    for (final match in anchors.allMatches(html)) {
      final block = match.group(0)!;
      final openTag = RegExp(r'^<a\b[^>]*>', caseSensitive: false)
          .firstMatch(block)?.group(0) ?? '';
      final classes = (_attr(openTag, 'class') ?? '').toLowerCase();
      if (!classes.split(RegExp(r'\s+')).contains('video-card')) continue;
      final url = _absolute(base, _attr(openTag, 'href') ?? '');
      if (url.isEmpty || !seen.add(url)) continue;
      final titleTag = RegExp(r'<h3\b[^>]*>(.*?)</h3>', caseSensitive: false, dotAll: true)
          .firstMatch(block)?.group(1) ?? '';
      final title = _clean(titleTag);
      if (title.isEmpty) continue;
      final imgTag = RegExp(r'<img\b[^>]*>', caseSensitive: false)
          .firstMatch(block)?.group(0) ?? '';
      final poster = _absolute(base, _attr(imgTag, 'src') ?? _attr(imgTag, 'data-src') ?? '');
      final episodeTag = RegExp(r'<p\b[^>]*class=["\x27][^"\x27]*number[^"\x27]*["\x27][^>]*>(.*?)</p>',
          caseSensitive: false, dotAll: true).firstMatch(block)?.group(1) ?? '';
      out.add(Anime3rbTitle(title: title, url: url, poster: poster,
          latestEpisode: _clean(episodeTag)));
    }
    return out;
  }

  static List<Anime3rbEpisode> parseEpisodes(String html, Uri base) {
    final out = <Anime3rbEpisode>[];
    final seen = <String>{};
    final anchors = RegExp(r'<a\b[^>]*>.*?</a>', caseSensitive: false, dotAll: true);
    for (final match in anchors.allMatches(html)) {
      final block = match.group(0)!;
      if (!block.toLowerCase().contains('video-data')) continue;
      final openTag = RegExp(r'^<a\b[^>]*>', caseSensitive: false)
          .firstMatch(block)?.group(0) ?? '';
      final url = _absolute(base, _attr(openTag, 'href') ?? '');
      if (url.isEmpty || !seen.add(url)) continue;
      final parts = RegExp(r'<(?:span|p)\b[^>]*>(.*?)</(?:span|p)>',
          caseSensitive: false, dotAll: true).allMatches(block)
          .map((m) => _clean(m.group(1) ?? '')).where((x) => x.isNotEmpty).toList();
      final text = _clean(block);
      final numberText = parts.isNotEmpty ? parts.first : text;
      final number = int.tryParse(_asciiDigits(numberText).replaceAll(RegExp(r'[^0-9]'), ''));
      final title = parts.length > 1 ? parts[1] : (numberText.isNotEmpty ? numberText : 'حلقة');
      final imgTag = RegExp(r'<img\b[^>]*>', caseSensitive: false)
          .firstMatch(block)?.group(0) ?? '';
      final poster = _absolute(base, _attr(imgTag, 'src') ?? _attr(imgTag, 'data-src') ?? '');
      out.add(Anime3rbEpisode(title: title, url: url, number: number, poster: poster));
    }
    return out;
  }

  static String? parsePlayerUrl(String episodeHtml, Uri base) {
    final normalized = episodeHtml.replaceAll(r'\/', '/').replaceAll(r'\u0026', '&').replaceAll('&amp;', '&');
    final match = RegExp(
      r'https?://video\.vid3rb\.com/player/[^"\x27\s<>]+',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (match == null) return null;
    final value = _absolute(base, match.group(0)!);
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.toLowerCase() != 'video.vid3rb.com' ||
        !uri.path.startsWith('/player/')) return null;
    return uri.toString();
  }

  static List<Anime3rbStream> parsePlayerSources(String playerHtml, Uri base) {
    final normalized = playerHtml.replaceAll(r'\u0026', '&').replaceAll('&amp;', '&');
    final match = RegExp(
      r'video_sources\s*=\s*(\[.*?\])\s*;',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(normalized);
    if (match == null) return const [];
    dynamic decoded;
    try { decoded = jsonDecode(match.group(1)!); } catch (_) { return const []; }
    if (decoded is! List) return const [];
    final out = <Anime3rbStream>[];
    final seen = <String>{};
    for (final raw in decoded.whereType<Map>()) {
      // Do not expose premium-only sources or attempt to bypass their access.
      final premium = raw['premium'] == true ||
          raw['premium'].toString().toLowerCase() == 'true';
      if (premium) continue;
      final url = _absolute(base, (raw['src'] ?? '').toString());
      if (url.isEmpty || !seen.add(url)) continue;
      final label = (raw['label'] ?? 'جودة متاحة').toString();
      final quality = int.tryParse(label.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      out.add(Anime3rbStream(url: url, label: label, quality: quality));
    }
    return out;
  }
}


/// Request headers attached to a Stremio stream. Stremio commonly places
/// them under behaviorHints.proxyHeaders.request; some providers use headers.
/// Unsafe header names/values are discarded before passing them to a player.
class StremioStreamHeaders {
  static Map<String, String> fromStream(Map<String, dynamic> stream) {
    final result = <String, String>{};
    final hints = stream['behaviorHints'];
    final proxy = hints is Map ? hints['proxyHeaders'] : null;
    final candidates = <dynamic>[
      stream['headers'],
      if (proxy is Map) proxy['request'],
    ];
    for (final candidate in candidates) {
      if (candidate is! Map) continue;
      for (final entry in candidate.entries) {
        final name = entry.key.toString().trim();
        final value = entry.value?.toString().trim() ?? '';
        if (!RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(name) ||
            value.isEmpty || RegExp(r'[\r\n]').hasMatch(value) || RegExp(r'\\[rn]').hasMatch(value)) {
          continue;
        }
        final lower = name.toLowerCase();
        if (const {'host', 'content-length', 'connection', 'transfer-encoding'}
            .contains(lower)) continue;
        final canonical = switch (lower) {
          'user-agent' => 'User-Agent',
          'referer' => 'Referer',
          'origin' => 'Origin',
          'cookie' => 'Cookie',
          'authorization' => 'Authorization',
          _ => name,
        };
        result.removeWhere((key, _) => key.toLowerCase() == lower);
        result[canonical] = value;
      }
    }
    return result;
  }
}

/// Converts the standard Stremio stream shapes into targets the app can
/// actually hand to its current player. Torrent-only entries remain explicit
/// unsupported targets until a torrent engine is installed.
class StremioStreamTarget {
  static String url(Map<String, dynamic> stream) {
    final ytId = (stream['ytId'] ?? '').toString().trim();
    if (ytId.isNotEmpty &&
        RegExp(r'^[A-Za-z0-9_-]{6,20}$').hasMatch(ytId)) {
      return 'https://www.youtube.com/watch?v=$ytId';
    }
    for (final key in const ['url', 'externalUrl']) {
      final raw = (stream[key] ?? '').toString().trim();
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return uri.toString();
      }
    }
    return '';
  }

  static bool getIsTorrent(Map<String, dynamic> stream) =>
      (stream['infoHash'] ?? '').toString().trim().isNotEmpty;

  static bool isPlayable(Map<String, dynamic> stream) => url(stream).isNotEmpty;

  static String label(Map<String, dynamic> stream) {
    for (final key in const ['name', 'title', 'description']) {
      final value = (stream[key] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    final hints = stream['behaviorHints'];
    if (hints is Map) {
      final filename = (hints['filename'] ?? '').toString().trim();
      if (filename.isNotEmpty) return filename;
    }
    if (getIsTorrent(stream)) return 'تورنت — يحتاج محرك تورنت';
    return 'سيرفر تشغيل';
  }

  static String quality(Map<String, dynamic> stream) {
    final explicit = (stream['quality'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    final source = '${label(stream)} ${stream['url'] ?? ''}';
    final match = RegExp(r'(2160|1440|1080|720|480|360)p?', caseSensitive: false)
        .firstMatch(source);
    return match == null ? '' : '${match.group(1)}p';
  }
}

/// Parsed Stremio addon manifest. This describes HTTP resources only; it does
/// not execute addon code or bypass authentication/DRM on provider services.

  const StremioAddonManifest({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.types,
    required this.resources,
    required this.catalogs,
  });

  final String id, name, description, version;
  final List<String> types, resources;
  final List<Map<String, dynamic>> catalogs;

  static StremioAddonManifest? parse(dynamic value) {
    if (value is! Map || value['resources'] is! List ||
        value['catalogs'] is! List) return null;
    final resources = <String>{};
    for (final raw in value['resources'] as List) {
      if (raw is String) {
        if (raw.trim().isNotEmpty) resources.add(raw.trim());
      } else if (raw is Map) {
        final name = (raw['name'] ?? '').toString().trim();
        if (name.isNotEmpty) resources.add(name);
      }
    }
    final catalogs = (value['catalogs'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => (e['id'] ?? '').toString().trim().isNotEmpty &&
            (e['type'] ?? '').toString().trim().isNotEmpty)
        .toList(growable: false);
    final types = value['types'] is List
        ? (value['types'] as List).map((e) => e.toString()).toList()
        : <String>[];
    return StremioAddonManifest(
      id: (value['id'] ?? '').toString(),
      name: (value['name'] ?? 'Stremio addon').toString(),
      description: (value['description'] ?? '').toString(),
      version: (value['version'] ?? '').toString(),
      types: types,
      resources: resources.toList(growable: false),
      catalogs: catalogs,
    );
  }

  bool supportsResource(String name) => resources.contains(name);

  /// Stremio resource path segments must not be allowed to inject extra URL
  /// path components. The format permits provider-defined media types, so
  /// accept safe identifiers instead of hard-coding movie/series only.
  static bool isSafeResourceSegment(String value) =>
      RegExp(r'^[A-Za-z0-9._:-]{1,128}$').hasMatch(value);
}
).hasMatch(ytId)) {
      return 'https://www.youtube.com/watch?v=$ytId';
    }
    for (final key in const ['url', 'externalUrl']) {
      final raw = (stream[key] ?? '').toString().trim();
      final uri = Uri.tryParse(raw);
      if (uri != null &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return uri.toString();
      }
    }
    return '';
  }

  static bool getIsTorrent(Map<String, dynamic> stream) =>
      (stream['infoHash'] ?? '').toString().trim().isNotEmpty;

  static bool isPlayable(Map<String, dynamic> stream) => url(stream).isNotEmpty;

  static String label(Map<String, dynamic> stream) {
    for (final key in const ['name', 'title', 'description']) {
      final value = (stream[key] ?? '').toString().trim();
      if (value.isNotEmpty) return value;
    }
    final hints = stream['behaviorHints'];
    if (hints is Map) {
      final filename = (hints['filename'] ?? '').toString().trim();
      if (filename.isNotEmpty) return filename;
    }
    if (getIsTorrent(stream)) return 'تورنت — يحتاج محرك تورنت';
    return 'سيرفر تشغيل';
  }

  static String quality(Map<String, dynamic> stream) {
    final explicit = (stream['quality'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    final source = '${label(stream)} ${stream['url'] ?? ''}';
    final match = RegExp(r'(2160|1440|1080|720|480|360)p?', caseSensitive: false)
        .firstMatch(source);
    return match == null ? '' : '${match.group(1)}p';
  }
}

/// Parsed Stremio addon manifest. This describes HTTP resources only; it does
/// not execute addon code or bypass authentication/DRM on provider services.
class StremioAddonManifest {
  const StremioAddonManifest({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.types,
    required this.resources,
    required this.catalogs,
  });

  final String id, name, description, version;
  final List<String> types, resources;
  final List<Map<String, dynamic>> catalogs;

  static StremioAddonManifest? parse(dynamic value) {
    if (value is! Map || value['resources'] is! List ||
        value['catalogs'] is! List) return null;
    final resources = <String>{};
    for (final raw in value['resources'] as List) {
      if (raw is String) {
        if (raw.trim().isNotEmpty) resources.add(raw.trim());
      } else if (raw is Map) {
        final name = (raw['name'] ?? '').toString().trim();
        if (name.isNotEmpty) resources.add(name);
      }
    }
    final catalogs = (value['catalogs'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => (e['id'] ?? '').toString().trim().isNotEmpty &&
            (e['type'] ?? '').toString().trim().isNotEmpty)
        .toList(growable: false);
    final types = value['types'] is List
        ? (value['types'] as List).map((e) => e.toString()).toList()
        : <String>[];
    return StremioAddonManifest(
      id: (value['id'] ?? '').toString(),
      name: (value['name'] ?? 'Stremio addon').toString(),
      description: (value['description'] ?? '').toString(),
      version: (value['version'] ?? '').toString(),
      types: types,
      resources: resources.toList(growable: false),
      catalogs: catalogs,
    );
  }

  bool supportsResource(String name) => resources.contains(name);

  /// Stremio resource path segments must not be allowed to inject extra URL
  /// path components. The format permits provider-defined media types, so
  /// accept safe identifiers instead of hard-coding movie/series only.
  static bool isSafeResourceSegment(String value) =>
      RegExp(r'^[A-Za-z0-9._:-]{1,128}$').hasMatch(value);
}
