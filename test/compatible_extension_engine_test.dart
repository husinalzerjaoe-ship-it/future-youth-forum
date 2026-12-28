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

    test('parses CloudStream repo.json and resolves plugin list URLs', () {
      final manifest = CloudStreamRepositoryManifest.parse({
        'name': '3rabi عربي',
        'manifestVersion': 1,
        'pluginLists': ['../builds/plugins.json'],
      }, Uri.parse('https://example.org/repo/repo.json'));
      expect(manifest, isNotNull);
      expect(manifest!.name, '3rabi عربي');
      expect(manifest.pluginLists.single.toString(),
          'https://example.org/builds/plugins.json');
    });

    test('parses CloudStream plugin metadata and filters disabled plugins at use time', () {
      final plugins = CloudStreamPluginInfo.parseList([
        {
          'name': 'Anime3rb',
          'internalName': 'Anim3rb',
          'url': 'builds/Anim3rb.cs3',
          'status': 1,
          'version': 2,
          'language': 'ar',
          'tvTypes': ['Anime', 'TvSeries'],
          'fileHash': 'sha256-test',
        },
        {'name': 'Disabled', 'url': 'disabled.cs3', 'status': 0},
        {'name': 'Unsafe', 'url': 'javascript:alert(1)', 'status': 1},
      ], Uri.parse('https://example.org/repo/plugins.json'));
      expect(plugins, hasLength(2));
      expect(plugins.first.name, 'Anime3rb');
      expect(plugins.first.url,
          'https://example.org/repo/builds/Anim3rb.cs3');
      expect(plugins.first.isEnabled, isTrue);
      expect(plugins.last.isEnabled, isFalse);
    });

    test('recognizes Anime3rb provider names', () {
      expect(Anime3rbAdapter.matchesPlugin('Anime3rb'), isTrue);
      expect(Anime3rbAdapter.matchesPlugin('Anim3rb'), isTrue);
      expect(Anime3rbAdapter.matchesPlugin('Other provider'), isFalse);
    });

    test('parses Anime3rb title cards and episode cards', () {
      final base = Uri.parse('https://anime3rb.com/');
      final home = Anime3rbAdapter.parseHome('''
        <a class="video-card" href="/anime/demo">
          <h3 class="title-name">Demo Anime</h3>
          <img src="/covers/demo.jpg"><p class="number">الحلقة 12</p>
        </a>
      ''', base);
      expect(home, hasLength(1));
      expect(home.single.title, 'Demo Anime');
      expect(home.single.url, 'https://anime3rb.com/anime/demo');
      expect(home.single.poster, 'https://anime3rb.com/covers/demo.jpg');

      final episodes = Anime3rbAdapter.parseEpisodes('''
        <div class="video-list">
          <a href="/watch/demo-12"><div class="video-data"><span>الحلقة 12</span><span>الحلقة الأخيرة</span></div></a>
        </div>
      ''', base);
      expect(episodes, hasLength(1));
      expect(episodes.single.number, 12);
      expect(episodes.single.url, 'https://anime3rb.com/watch/demo-12');
    });

    test('parses Arabic-Indic episode numbers and rejects unsafe episode links', () {
      final episodes = Anime3rbAdapter.parseEpisodes('''
        <a href="/watch/arabic"><div class="video-data"><span>الحلقة ١٢</span><span>الحلقة ١٢</span></div></a>
        <a href="javascript:alert(1)"><div class="video-data"><span>الحلقة ١٣</span></div></a>
      ''', Uri.parse('https://anime3rb.com/anime/demo'));
      expect(episodes, hasLength(1));
      expect(episodes.single.number, 12);
      expect(episodes.single.url, 'https://anime3rb.com/watch/arabic');
    });
    test('extracts player URL and excludes premium sources', () {
      final episode = Anime3rbAdapter.parsePlayerUrl(
        r'<iframe src="https:\/\/video.vid3rb.com\/player\/abc?x=1&amp;y=2"></iframe>',
        Uri.parse('https://anime3rb.com/watch/1'),
      );
      expect(episode, 'https://video.vid3rb.com/player/abc?x=1&y=2');

      final streams = Anime3rbAdapter.parsePlayerSources('''
        var video_sources = [
          {"src":"https://cdn.example/free.m3u8","label":"1080p","premium":false},
          {"src":"https://cdn.example/paid.m3u8","label":"4K","premium":true}
        ];
      ''', Uri.parse('https://video.vid3rb.com/player/abc'));
      expect(streams, hasLength(1));
      expect(streams.single.url, 'https://cdn.example/free.m3u8');
      expect(streams.single.quality, 1080);
    });

    test('extracts Stremio request headers from behavior hints and headers', () {
      final headers = StremioStreamHeaders.fromStream({
        'headers': {'User-Agent': 'Provider UA', 'X-Provider': 'alpha'},
        'behaviorHints': {
          'proxyHeaders': {
            'request': {
              'Referer': 'https://provider.example/',
              'Cookie': 'session=abc',
              'Host': 'evil.example',
              'X-Bad': 'line\\nbreak',
            },
          },
        },
      });
      expect(headers['User-Agent'], 'Provider UA');
      expect(headers['Referer'], 'https://provider.example/');
      expect(headers['Cookie'], 'session=abc');
      expect(headers['X-Provider'], 'alpha');
      expect(headers.containsKey('Host'), isFalse);
      expect(headers.containsKey('X-Bad'), isFalse);
    });

    test('normalizes Stremio direct, external and YouTube stream targets', () {
      expect(StremioStreamTarget.url({
        'url': 'https://cdn.example/video.m3u8',
      }), 'https://cdn.example/video.m3u8');
      expect(StremioStreamTarget.url({
        'externalUrl': 'https://cdn.example/watch/1',
      }), 'https://cdn.example/watch/1');
      expect(StremioStreamTarget.url({
        'ytId': 'dQw4w9WgXcQ',
      }), 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(StremioStreamTarget.url({
        'url': 'javascript:alert(1)',
        'infoHash': '0123456789abcdef',
      }), isEmpty);
    });

    test('labels Stremio stream quality and keeps torrent-only entries distinct', () {
      expect(StremioStreamTarget.quality({
        'name': 'Server 1080p',
      }), '1080p');
      expect(StremioStreamTarget.getIsTorrent({
        'infoHash': '0123456789abcdef',
      }), isTrue);
      expect(StremioStreamTarget.isPlayable({
        'infoHash': '0123456789abcdef',
      }), isFalse);
      expect(StremioStreamTarget.label({
        'infoHash': '0123456789abcdef',
      }), contains('يحتاج محرك تورنت'));
    });

    test('parses Stremio catalog resources in string and object forms', () {
      final addon = StremioAddonManifest.parse({
        'id': 'org.example.addon',
        'name': 'Example addon',
        'version': '1.2.0',
        'resources': [
          'catalog',
          {'name': 'meta', 'types': ['movie', 'series']},
          {'name': 'stream', 'types': ['movie']},
        ],
        'types': ['movie', 'series'],
        'catalogs': [
          {'type': 'movie', 'id': 'popular', 'name': 'Popular'},
          {'type': 'series', 'id': 'shows'},
          {'type': 'invalid'},
        ],
      });

      expect(addon, isNotNull);
      expect(addon!.name, 'Example addon');
      expect(addon.version, '1.2.0');
      expect(addon.supportsResource('catalog'), isTrue);
      expect(addon.supportsResource('stream'), isTrue);
      expect(addon.catalogs, hasLength(2));
      expect(addon.catalogs.first['id'], 'popular');
      expect(StremioAddonManifest.isSafeResourceSegment('hentai'), isTrue);
      expect(StremioAddonManifest.isSafeResourceSegment('anime-tv_2'), isTrue);
      expect(StremioAddonManifest.isSafeResourceSegment('kitsu:12345'), isTrue);
      expect(StremioAddonManifest.isSafeResourceSegment('../movie'), isFalse);
      expect(StremioAddonManifest.isSafeResourceSegment('movie/extra'), isFalse);
      expect(StremioAddonManifest.isSafeResourceSegment(''), isFalse);
    });

    test('accepts raw and wrapped Stremio addon manifests with catalog resources', () {
      final raw = {
        'id': 'org.arprov.addon',
        'name': 'ArProv',
        'version': '0.1.6',
        'resources': ['catalog', {'name': 'meta'}, {'name': 'stream'}],
        'types': ['movie', 'series', 'anime'],
        'catalogs': [
          {'type': 'movie', 'id': 'arabic-movies', 'name': 'أفلام عربية'},
          {'type': 'series', 'id': 'arabic-series', 'name': 'مسلسلات عربية'},
        ],
      };
      expect(StremioAddonManifest.isManifest(raw), isTrue);
      expect(StremioAddonManifest.isManifest({'manifest': raw, 'transportUrl': 'https://example.org/manifest.json'}), isTrue);
      final parsed = StremioAddonManifest.parse({'addon': {'manifest': raw}});
      expect(parsed, isNotNull);
      expect(parsed!.name, 'ArProv');
      expect(parsed.supportsResource('catalog'), isTrue);
      expect(parsed.catalogs, hasLength(2));
    });

    test('rejects malformed Stremio manifests without catalog resources', () {
      expect(StremioAddonManifest.parse({
        'resources': ['meta', 'stream'],
        'catalogs': [{'type': 'movie', 'id': 'popular'}],
      })!.supportsResource('catalog'), isFalse);
      expect(StremioAddonManifest.parse({'catalogs': []}), isNull);
      expect(StremioAddonManifest.parse({'resources': ['catalog'], 'catalogs': 'bad'}), isNull);
    });
  });
}
