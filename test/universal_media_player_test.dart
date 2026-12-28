import 'package:future_youth_forum/vendor/better_player_hls/hls_playlist_parser.dart';
import 'package:future_youth_forum/vendor/better_player_hls/hls_master_playlist.dart';
import 'package:future_youth_forum/vendor/better_player_hls/hls_media_playlist.dart';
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

  group('DASH quality parser', () {
    test('extracts explicit representation BaseURL variants', () {
      const manifest = '''
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011">
  <Period><AdaptationSet mimeType="video/mp4">
    <Representation id="low" bandwidth="800000" width="640" height="360">
      <BaseURL>video/360.mp4</BaseURL>
    </Representation>
    <Representation id="high" bandwidth="2500000" width="1920" height="1080">
      <BaseURL>video/1080.mp4</BaseURL>
    </Representation>
  </AdaptationSet></Period>
</MPD>
''';
      final qualities = UniversalDashQualityParser.parse(
        manifest,
        Uri.parse('https://cdn.example.com/manifest/main.mpd'),
      );
      expect(qualities, hasLength(2));
      expect(qualities.map((entry) => entry.key).toSet(), {'360p', '1080p'});
      expect(qualities.map((entry) => entry.value.toString()).toSet(), {
        'https://cdn.example.com/manifest/video/360.mp4',
        'https://cdn.example.com/manifest/video/1080.mp4',
      });
    });

    test('leaves SegmentTemplate-only manifests adaptive', () {
      const manifest = '''
<MPD xmlns="urn:mpeg:dash:schema:mpd:2011">
  <Period><AdaptationSet>
    <SegmentTemplate media="chunk-segment.m4s" initialization="init.mp4"/>
    <Representation id="adaptive" bandwidth="1200000" height="720"/>
  </AdaptationSet></Period>
</MPD>
''';
      expect(
        UniversalDashQualityParser.parse(
          manifest,
          Uri.parse('https://cdn.example.com/live/manifest.mpd'),
        ),
        isEmpty,
      );
    });
  });

  group('Vendored Better Player HLS parser', () {
    test('reads all variants and resolves relative stream URLs', () async {
      const source = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
360/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
720/index.m3u8
''';
      final playlist = await HlsPlaylistParser.create().parseString(
        Uri.parse('https://cdn.example/master.m3u8'),
        source,
      );
      expect(playlist, isA<HlsMasterPlaylist>());
      final master = playlist as HlsMasterPlaylist;
      expect(master.variants, hasLength(2));
      expect(master.variants.map((item) => item.format.height),
          containsAll([360, 720]));
      expect(master.variants.map((item) => item.url.toString()), containsAll([
        'https://cdn.example/360/index.m3u8',
        'https://cdn.example/720/index.m3u8',
      ]));
    });

    test('recognizes a media playlist without master variants', () async {
      const source = '''
#EXTM3U
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:1
#EXTINF:9.5,
segment-1.ts
#EXT-X-ENDLIST
''';
      final playlist = await HlsPlaylistParser.create().parseString(
        Uri.parse('https://cdn.example/level/index.m3u8'),
        source,
      );
      expect(playlist, isA<HlsMediaPlaylist>());
    });
  });

}
