import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/sports_rss.dart';

void main() {
  test('parses RSS headlines, publication dates and secure thumbnails', () {
    const xml = '''
      <rss version="2.0"><channel><item>
        <title>Goal &amp; victory</title>
        <link>https://sports.example/news/1</link>
        <pubDate>Sun, 27 Dec 2026 18:00:00 GMT</pubDate>
        <enclosure url="https://img.example/goal.jpg" type="image/jpeg" />
      </item></channel></rss>
    ''';
    final entries = parseSportsRss(xml, source: 'Test Sport');
    expect(entries, hasLength(1));
    expect(entries.single.title, 'Goal & victory');
    expect(entries.single.url, 'https://sports.example/news/1');
    expect(entries.single.source, 'Test Sport');
    expect(entries.single.published, contains('27 Dec 2026'));
    expect(entries.single.imageUrl, 'https://img.example/goal.jpg');
  });

  test('rejects malformed article links and insecure image URLs', () {
    const xml = '''
      <rss version="2.0"><channel>
        <item><title>Unsafe</title><link>javascript:alert(1)</link></item>
        <item><title>Safe article</title><link>https://sports.example/2</link>
          <enclosure url="http://img.example/image.jpg" type="image/jpeg" />
        </item>
      </channel></rss>
    ''';
    final entries = parseSportsRss(xml, source: 'Test');
    expect(entries, hasLength(1));
    expect(entries.single.imageUrl, isEmpty);
  });
}
