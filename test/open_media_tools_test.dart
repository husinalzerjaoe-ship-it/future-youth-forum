import 'package:flutter_test/flutter_test.dart';
import 'package:future_youth_forum/open_media_tools.dart';

void main() {
  test('M3U parser keeps title, category and valid stream URLs', () {
    const playlist = '''
#EXTM3U
#EXTINF:-1 group-title="أفلام",فيلم تجريبي
https://media.example/movie.m3u8
#EXTINF:-1 group-title="رياضة",قناة رياضية
https://media.example/live/stream
#EXTINF:-1,رابط غير صالح
javascript:alert(1)
''';
    final items = OpenMediaToolsPage.parseM3u(playlist);
    expect(items, hasLength(2));
    expect(items.first.title, 'فيلم تجريبي');
    expect(items.first.category, 'أفلام');
    expect(items.first.kind, 'HLS');
    expect(items.last.category, 'رياضة');
  });

  test('HLS master parser returns resolution and variant URL', () {
    const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=1280x720
720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=600000,RESOLUTION=854x480
480/index.m3u8
''';
    final variants = OpenMediaToolsPage.parseHlsVariants(master);
    expect(variants, hasLength(2));
    expect(variants.first, '720p|720/index.m3u8');
    expect(variants.last, '480p|480/index.m3u8');
  });
}
