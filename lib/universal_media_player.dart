import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:xml/xml.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'vendor/better_player_hls/hls_master_playlist.dart';
import 'vendor/better_player_hls/hls_playlist_parser.dart';
import 'vlc_media_engine.dart';
import 'media_kit_player.dart';

/// URL classification shared by the cinema UI and tests.
enum MediaLinkKind { direct, webPage, invalid }

enum _UniversalPlayerEngine { automatic, app, web, vlc, mediaKit, external }

/// Parses explicit DASH representation URLs for manual quality selection.
/// SegmentTemplate-only manifests stay adaptive and are selected by the player.
class UniversalDashQualityParser {
  static List<MapEntry<String, Uri>> parse(String manifest, Uri manifestUri) {
    try {
      final document = XmlDocument.parse(manifest);
      final output = <MapEntry<String, Uri>>[];
      for (final representation in document.findAllElements('Representation')) {
        final baseElements = representation.children
            .whereType<XmlElement>()
            .where((element) => element.name.local == 'BaseURL');
        if (baseElements.isEmpty) continue;
        final rawBase = baseElements.first.innerText.trim();
        if (rawBase.isEmpty) continue;
        final height = int.tryParse(representation.getAttribute('height') ?? '');
        final width = int.tryParse(representation.getAttribute('width') ?? '');
        final bandwidth = int.tryParse(representation.getAttribute('bandwidth') ?? '');
        final label = height != null
            ? '${height}p'
            : width != null
                ? '${width}w'
                : bandwidth != null
                    ? '${(bandwidth / 1000).round()} kbps'
                    : (representation.getAttribute('id') ?? 'جودة متاحة');
        final resolved = manifestUri.resolve(rawBase);
        if (resolved.scheme == 'http' || resolved.scheme == 'https') {
          output.add(MapEntry(label, resolved));
        }
      }
      final unique = <String, MapEntry<String, Uri>>{};
      for (final item in output) {
        unique['${item.key}|${item.value}'] = item;
      }
      return unique.values.toList();
    } catch (_) {
      return <MapEntry<String, Uri>>[];
    }
  }
}

class UniversalMediaLink {
  static const _directExtensions = <String>{
    'mp4', 'm4v', 'mov', 'webm', 'mkv', 'm3u8', 'mpd',
    'ism', 'isml', 'mp3', 'm4a', 'aac', 'ts', 'mpeg', 'mpg',
    'flv', 'ogv', 'ogg', 'wav', 'flac',
  };

  static Uri? parse(String value) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    return uri;
  }

  static MediaLinkKind classify(String value) {
    final uri = parse(value);
    if (uri == null) return MediaLinkKind.invalid;
    final path = uri.path.toLowerCase();
    final extension = path.contains('.') ? path.split('.').last : '';
    final format = (uri.queryParameters['type'] ??
        uri.queryParameters['format'] ?? '').toLowerCase();
    if (_directExtensions.contains(extension) ||
        _directExtensions.contains(format) ||
        uri.path.toLowerCase().contains('.m3u8/')) {
      return MediaLinkKind.direct;
    }
    return MediaLinkKind.webPage;
  }

  static Map<String, String> headers({
    String referer = '',
    String userAgent = '',
    String cookie = '',
  }) {
    final result = <String, String>{'Accept': '*/*'};
    if (referer.trim().isNotEmpty) result['Referer'] = referer.trim();
    if (userAgent.trim().isNotEmpty) result['User-Agent'] = userAgent.trim();
    if (cookie.trim().isNotEmpty) result['Cookie'] = cookie.trim();
    return result;
  }
}

class UniversalMediaPlayerPage extends StatefulWidget {
  const UniversalMediaPlayerPage({
    super.key,
    this.initialUrl = '',
    this.title = 'المشغّل الشامل',
    this.forceWeb = false,
    this.initialReferer = '',
    this.initialUserAgent = '',
    this.allowAlternateEngine = true,
    this.initialHeaders = const <String, String>{},
  });
  final String initialUrl;
  final String title;
  final bool forceWeb;
  final String initialReferer;
  final String initialUserAgent;
  final bool allowAlternateEngine;
  final Map<String, String> initialHeaders;

  @override
  State<UniversalMediaPlayerPage> createState() =>
      _UniversalMediaPlayerPageState();
}

class _UniversalMediaPlayerPageState extends State<UniversalMediaPlayerPage> {
  final _url = TextEditingController();
  final _referer = TextEditingController();
  final _userAgent = TextEditingController();
  final _cookie = TextEditingController();
  VideoPlayerController? _video;
  WebViewController? _web;
  bool _busy = false;
  bool _webMode = false;
  bool _showAdvanced = false;
  String? _error;
  double _speed = 1;
  List<MapEntry<String, Uri>> _qualities = <MapEntry<String, Uri>>[];
  String _qualityLabel = 'تلقائي';
  _UniversalPlayerEngine _selectedEngine = _UniversalPlayerEngine.automatic;

  @override
  void initState() {
    super.initState();
    _url.text = widget.initialUrl;
    _referer.text = widget.initialReferer;
    _userAgent.text = widget.initialUserAgent;
    if (widget.initialUrl.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _referer.dispose();
    _userAgent.dispose();
    _cookie.dispose();
    _video?.dispose();
    super.dispose();
  }

  Map<String, String> get _headers => <String, String>{
        ...widget.initialHeaders,
        ...UniversalMediaLink.headers(
          referer: _referer.text,
          userAgent: _userAgent.text,
          cookie: _cookie.text,
        ),
      };

  Future<MediaLinkKind> _detectKind(Uri uri) async {
    final initial = UniversalMediaLink.classify(uri.toString());
    if (initial == MediaLinkKind.direct) return initial;
    // Some CDNs expose a stream without a file extension. A HEAD request can
    // identify these by MIME type while following ordinary HTTP redirects.
    try {
      final response = await http.head(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      final type = (response.headers['content-type'] ?? '').toLowerCase();
      if (type.startsWith('video/') || type.startsWith('audio/') ||
          type.contains('mpegurl') || type.contains('dash+xml') ||
          type.contains('vnd.apple.mpegurl')) {
        return MediaLinkKind.direct;
      }
    } catch (_) {
      // A blocked HEAD request is common on embed hosts; let WebView handle it.
    }
    return MediaLinkKind.webPage;
  }

  Future<void> _play() async {
    final uri = UniversalMediaLink.parse(_url.text);
    if (uri == null) {
      setState(() => _error = 'الرابط غير صالح. استخدم رابط HTTP أو HTTPS.');
      return;
    }
    await _video?.dispose();
    _video = null;
    _qualities = <MapEntry<String, Uri>>[];
    _qualityLabel = 'تلقائي';
    setState(() {
      _busy = true;
      _error = null;
      _web = null;
    });
    _webMode = widget.forceWeb ||
        _selectedEngine == _UniversalPlayerEngine.web ||
        (_selectedEngine == _UniversalPlayerEngine.automatic &&
            await _detectKind(uri) == MediaLinkKind.webPage);
    if (!mounted) return;
    if (_webMode) {
      _openWeb(uri);
      return;
    }
    try {
      final selectedUri = await _resolveQuality(uri);
      final controller = VideoPlayerController.networkUrl(
        selectedUri,
        httpHeaders: _headers,
      );
      _video = controller;
      await controller.initialize().timeout(const Duration(seconds: 40));
      if (!mounted) return;
      await controller.play();
      setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'تعذر تشغيل البث المباشر: $e';
      });
    }
  }

  Future<Uri> _resolveQuality(Uri uri) async {
    final isHls = uri.path.toLowerCase().endsWith('.m3u8');
    final isDash = uri.path.toLowerCase().endsWith('.mpd');
    if (!isHls && !isDash) return uri;
    try {
      final response = await http.get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return uri;
      if (isDash) {
        _qualities = UniversalDashQualityParser.parse(response.body, uri);
        return uri;
      }
      final playlist = await HlsPlaylistParser.create().parseString(uri, response.body);
      if (playlist is! HlsMasterPlaylist) {
        _qualities = <MapEntry<String, Uri>>[];
        return uri;
      }
      final variants = <MapEntry<String, Uri>>[];
      for (final variant in playlist.variants) {
        final height = variant.format.height;
        final bitrate = variant.format.averageBitrate ?? variant.format.bitrate;
        final label = height != null ? '${height}p'
            : bitrate != null ? '${(bitrate / 1000).round()} kbps' : 'جودة متاحة';
        variants.add(MapEntry(label, variant.url));
      }
      final unique = <String, MapEntry<String, Uri>>{};
      for (final variant in variants) {
        unique['${variant.key}|${variant.value}'] = variant;
      }
      _qualities = unique.values.toList();
      return uri;
    } catch (_) {
      // Keep the original stream usable if a provider publishes a non-standard manifest.
      return uri;
    }
  }
  Future<void> _selectQuality(MapEntry<String, Uri> quality) async {
    final old = _video;
    if (old == null) return;
    final position = old.value.position;
    final wasPlaying = old.value.isPlaying;
    final speed = old.value.playbackSpeed;
    await old.pause();
    setState(() { _busy = true; _error = null; });
    VideoPlayerController? replacement;
    try {
      replacement = VideoPlayerController.networkUrl(
        quality.value,
        httpHeaders: _headers,
      );
      await replacement.initialize().timeout(const Duration(seconds: 40));
      await replacement.setPlaybackSpeed(speed);
      await replacement.seekTo(position);
      if (wasPlaying) await replacement.play();
      if (!mounted) {
        await replacement.dispose();
        return;
      }
      _video = replacement;
      _qualityLabel = quality.key;
      await old.dispose();
      setState(() => _busy = false);
    } catch (e) {
      await replacement?.dispose();
      if (wasPlaying) { try { await old.play(); } catch (_) {} }
      if (mounted) setState(() {
        _busy = false;
        _error = 'تعذر تغيير الجودة، أبقينا التشغيل السابق: $e';
      });
    }
  }

  Future<void> _selectAutoQuality() async {
    _qualityLabel = 'تلقائي';
    await _play();
  }

  void _openWeb(Uri uri) {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF080808))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() { _busy = true; _error = null; });
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _busy = false);
        },
        onWebResourceError: (e) {
          if (mounted) setState(() {
            _busy = false;
            _error = 'تعذر تحميل صفحة السيرفر: ${e.description}';
          });
        },
      ));
    _web = controller;
    controller.loadRequest(uri, headers: _headers);
  }

  Future<void> _openExternal() async {
    final uri = UniversalMediaLink.parse(_url.text);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<Uri> _chooseQualityForEngine(Uri uri) async {
    if (!uri.path.toLowerCase().endsWith('.m3u8') &&
        !uri.path.toLowerCase().endsWith('.mpd')) return uri;
    await _resolveQuality(uri);
    if (_qualities.isEmpty || !mounted) return uri;
    final selected = await showModalBottomSheet<Uri>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              leading: Icon(Icons.high_quality),
              title: Text('اختيار جودة البث'),
              subtitle: Text('ينطبق الاختيار على محرك التشغيل المحدد'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome),
              title: const Text('تلقائي / الجودة الأصلية'),
              onTap: () => Navigator.pop(sheetContext, uri),
            ),
            ..._qualities.map((quality) => ListTile(
              leading: const Icon(Icons.hd),
              title: Text(quality.key),
              onTap: () => Navigator.pop(sheetContext, quality.value),
            )),
          ],
        ),
      ),
    );
    return selected ?? uri;
  }

  Future<void> _openVlcEngine() async {
    final uri = UniversalMediaLink.parse(_url.text);
    if (uri == null || await _detectKind(uri) != MediaLinkKind.direct) {
      _showEngineMessage('محرك VLC يحتاج رابط بث مباشر أو ملف فيديو.');
      return;
    }
    final selectedUri = await _chooseQualityForEngine(uri);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VlcMediaEnginePage(
        url: selectedUri.toString(),
        title: widget.title,
        referer: _referer.text.trim(),
        userAgent: _userAgent.text.trim(),
      ),
    ));
  }

  Future<void> _openMediaKitEngine() async {
    final uri = UniversalMediaLink.parse(_url.text);
    if (uri == null || await _detectKind(uri) != MediaLinkKind.direct) {
      _showEngineMessage('محرك MediaKit يحتاج رابط بث مباشر أو ملف فيديو.');
      return;
    }
    final selectedUri = await _chooseQualityForEngine(uri);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MediaKitPlayerPage(
        url: selectedUri.toString(),
        title: widget.title,
        headers: _headers,
      ),
    ));
  }

  void _showEngineMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _chooseEngine(_UniversalPlayerEngine engine) async {
    if (engine == _UniversalPlayerEngine.vlc) {
      await _openVlcEngine();
      return;
    }
    if (engine == _UniversalPlayerEngine.mediaKit) {
      await _openMediaKitEngine();
      return;
    }
    if (engine == _UniversalPlayerEngine.external) {
      await _openExternal();
      return;
    }
    setState(() => _selectedEngine = engine);
    await _play();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.title),
            actions: [
              IconButton(
                tooltip: 'إعدادات الرابط',
                onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
                icon: const Icon(Icons.tune),
              ),
              PopupMenuButton<_UniversalPlayerEngine>(
                tooltip: 'اختيار مشغّل الفيديو',
                icon: const Icon(Icons.video_settings_outlined),
                onSelected: _chooseEngine,
                itemBuilder: (_) => <PopupMenuEntry<_UniversalPlayerEngine>>[
                  const PopupMenuItem(
                    value: _UniversalPlayerEngine.automatic,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.auto_awesome),
                      title: Text('تلقائي (الأنسب للرابط)'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _UniversalPlayerEngine.app,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.smart_display),
                      title: Text('مشغّل التطبيق'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _UniversalPlayerEngine.web,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.web),
                      title: Text('مشغّل صفحة السيرفر'),
                    ),
                  ),
                  if (widget.allowAlternateEngine)
                    const PopupMenuItem(
                      value: _UniversalPlayerEngine.vlc,
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.video_library),
                        title: Text('VLC'),
                      ),
                    ),
                  const PopupMenuItem(
                    value: _UniversalPlayerEngine.mediaKit,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.movie_filter_outlined),
                      title: Text('MediaKit (محرك إضافي)'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: _UniversalPlayerEngine.external,
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.open_in_new),
                      title: Text('مشغّل خارجي'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    hintText: 'الصق رابط الحلقة أو السيرفر هنا',
                    prefixIcon: const Icon(Icons.link),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.play_arrow),
                      onPressed: _busy ? null : _play,
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _play(),
                ),
                if (_showAdvanced) ...[
                  const SizedBox(height: 8),
                  TextField(controller: _referer, textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'Referer (اختياري)')),
                  TextField(controller: _userAgent, textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'User-Agent (اختياري)')),
                  TextField(controller: _cookie, textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'Cookie (اختياري)')),
                  const Text('أدخل فقط بيانات جلسة تملكها أو لديك إذن باستخدامها.',
                    style: TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ]),
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: _webMode && _web != null
                  ? (defaultTargetPlatform == TargetPlatform.android
                    ? WebViewWidget.fromPlatformCreationParams(
                        params: AndroidWebViewWidgetCreationParams(
                          controller: _web!.platform,
                          displayWithHybridComposition: true,
                        ),
                      )
                    : WebViewWidget(controller: _web!))
                  : _video?.value.isInitialized == true
                      ? Center(
                          child: AspectRatio(
                            aspectRatio: _video!.value.aspectRatio > 0
                                ? _video!.value.aspectRatio : 16 / 9,
                            child: VideoPlayer(_video!),
                          ),
                        )
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(_error == null ? Icons.movie_outlined :
                                  Icons.error_outline, size: 52, color: Colors.white54),
                                const SizedBox(height: 12),
                                Text(_error ?? 'الصق رابطاً واضغط تشغيل',
                                  textAlign: TextAlign.center),
                                if (_error != null) ...[
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: () {
                                      final uri = UniversalMediaLink.parse(_url.text);
                                      if (uri != null) {
                                        setState(() { _error = null; _webMode = true; });
                                        _openWeb(uri);
                                      }
                                    },
                                    icon: const Icon(Icons.web),
                                    label: const Text('جرّب فتحه داخل صفحة السيرفر'),
                                  ),
                                  TextButton(onPressed: _openExternal,
                                    child: const Text('فتح في متصفح خارجي')),
                                ],
                              ],
                            ),
                          ),
                        ),
            ),
            if (_video?.value.isInitialized == true)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Column(children: [
                  VideoProgressIndicator(_video!, allowScrubbing: true),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(onPressed: () => _video!.seekTo(
                      _video!.value.position - const Duration(seconds: 10)),
                      icon: const Icon(Icons.replay_10)),
                    IconButton(onPressed: () {
                      if (_video!.value.isPlaying) {
                        _video!.pause();
                      } else {
                        _video!.play();
                      }
                      setState(() {});
                    }, icon: Icon(_video!.value.isPlaying
                        ? Icons.pause : Icons.play_arrow)),
                    IconButton(onPressed: () => _video!.seekTo(
                      _video!.value.position + const Duration(seconds: 10)),
                      icon: const Icon(Icons.forward_10)),
                    PopupMenuButton<int>(
                      tooltip: 'اختيار جودة الفيديو',
                      onSelected: (index) {
                        if (index == -1) {
                          _selectAutoQuality();
                        } else {
                          _selectQuality(_qualities[index]);
                        }
                      },
                      itemBuilder: (_) => <PopupMenuEntry<int>>[
                        const PopupMenuItem<int>(value: -1, child: Text('تلقائي (حسب المصدر)')),
                        ...List.generate(_qualities.length, (i) =>
                          PopupMenuItem<int>(value: i, child: Text(_qualities[i].key))),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(child: Text(
                          _qualityLabel == 'تلقائي' ? 'الجودة ▾' : '$_qualityLabel ▾',
                          style: const TextStyle(fontWeight: FontWeight.bold))),
                      ),
                    ),
                    PopupMenuButton<double>(
                      tooltip: 'سرعة التشغيل',
                      initialValue: _speed,
                      onSelected: (v) {
                        _speed = v;
                        _video!.setPlaybackSpeed(v);
                        setState(() {});
                      },
                      itemBuilder: (_) => <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                          .map((v) => PopupMenuItem(value: v, child: Text('${v}x')))
                          .toList(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('${_speed}x'),
                      ),
                    ),
                  ]),
                ]),
              ),
          ]),
        ),
      );
}
