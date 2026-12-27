import 'package:xml/xml.dart';

class SportsRssEntry {
  const SportsRssEntry({required this.title, required this.url, required this.source, required this.published, this.imageUrl = ''});
  final String title, url, source, published, imageUrl;
}

/// Parses public RSS 2.0 publisher feeds without scraping full article pages.
/// Only HTTP(S) article and image URLs are accepted.
List<SportsRssEntry> parseSportsRss(String body, {required String source}) {
  final document = XmlDocument.parse(body);
  return document.findAllElements('item').map((item) {
    String value(String tag) {
      final nodes = item.findElements(tag);
      return nodes.isEmpty ? '' : nodes.first.innerText.trim();
    }
    final title = value('title');
    final link = value('link');
    final uri = Uri.tryParse(link);
    if (title.isEmpty || uri == null || !const ['http', 'https'].contains(uri.scheme) || uri.host.isEmpty) return null;
    var imageUrl = '';
    for (final node in item.descendants.whereType<XmlElement>()) {
      final tag = node.name.qualified.toLowerCase();
      if (tag.endsWith('thumbnail') || tag.endsWith('content') || tag == 'enclosure') {
        final candidate = node.getAttribute('url') ?? node.getAttribute('href') ?? '';
        final image = Uri.tryParse(candidate);
        if (image != null && image.scheme == 'https' && image.host.isNotEmpty) {
          imageUrl = candidate;
          break;
        }
      }
    }
    return SportsRssEntry(title: title, url: uri.toString(), source: source,
      published: value('pubDate'), imageUrl: imageUrl);
  }).whereType<SportsRssEntry>().toList(growable: false);
}
