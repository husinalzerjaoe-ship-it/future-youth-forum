import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/universal_media_player.dart';

void main() {
  group('universal media URL detection', () {
    test('accepts common provider embed pages', () {
      expect(isSupportedMediaSourceUrl('https://hgcloud.to/e/c3o0w6dl2vrn'), isTrue);
      expect(isSupportedMediaSourceUrl('https://morencius.com/v/pj130d89he6q'), isTrue);
      expect(isSupportedMediaSourceUrl('https://mixdrop.top/e/nlmk9ondhllk73e'), isTrue);
      expect(isSupportedMediaSourceUrl('https://playmogo.com/e/2y9fx5rbdg41'), isTrue);
      expect(isSupportedMediaSourceUrl('https://vk.com/video_ext.php?oid=1&id=2'), isTrue);
    });

    test('accepts direct MP4 and HLS streams', () {
      expect(isDirectMediaStreamUrl('https://cdn.example/video.mp4'), isTrue);
      expect(isDirectMediaStreamUrl('https://cdn.example/live/index.m3u8'), isTrue);
      expect(isDirectMediaStreamUrl('https://cdn.example/play?format=hls'), isTrue);
    });

    test('does not classify ordinary provider pages as direct streams', () {
      expect(isDirectMediaStreamUrl('https://mixdrop.top/e/abc123'), isFalse);
      expect(isDirectMediaStreamUrl('https://vk.com/video_ext.php?oid=1&id=2'), isFalse);
    });

    test('rejects invalid or unsupported schemes', () {
      expect(isSupportedMediaSourceUrl('javascript:alert(1)'), isFalse);
      expect(isSupportedMediaSourceUrl('file:///sdcard/video.mp4'), isFalse);
      expect(isSupportedMediaSourceUrl('not a url'), isFalse);
    });
  });
}
