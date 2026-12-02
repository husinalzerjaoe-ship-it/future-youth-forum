import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/universal_media_player.dart';

void main() {
  group('UniversalMediaLink', () {
    test('recognizes common direct media formats', () {
      for (final url in [
        'https://cdn.example/video.mp4',
        'https://cdn.example/master.m3u8?token=abc',
        'https://cdn.example/manifest.mpd',
        'https://cdn.example/movie.webm',
        'https://cdn.example/file.mkv',
        'https://cdn.example/stream.ts',
      ]) {
        expect(UniversalMediaLink.classify(url), MediaLinkKind.direct,
            reason: url);
      }
    });

    test('routes provider pages and embeds to WebView fallback', () {
      for (final url in [
        'https://vk.com/video_ext.php?oid=1&id=2',
        'https://hgcloud.to/e/example',
        'https://mixdrop.top/e/example',
        'https://playmogo.com/e/example',
        'https://morencius.com/v/example',
      ]) {
        expect(UniversalMediaLink.classify(url), MediaLinkKind.webPage,
            reason: url);
      }
    });

    test('rejects unsupported or unsafe schemes', () {
      expect(UniversalMediaLink.classify('javascript:alert(1)'),
          MediaLinkKind.invalid);
      expect(UniversalMediaLink.classify('file:///sdcard/video.mp4'),
          MediaLinkKind.invalid);
      expect(UniversalMediaLink.classify('not a url'),
          MediaLinkKind.invalid);
    });

    test('adds only optional user-supplied request headers', () {
      expect(UniversalMediaLink.headers(
        referer: 'https://site.example/',
        userAgent: 'TestAgent',
        cookie: 'session=owned',
      ), {
        'Accept': '*/*',
        'Referer': 'https://site.example/',
        'User-Agent': 'TestAgent',
        'Cookie': 'session=owned',
      });
    });
  });
}
