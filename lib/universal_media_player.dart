import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// URL classification shared by the cinema UI and tests.
enum MediaLinkKind { direct, webPage, invalid }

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
  });
  final String initialUrl;
  final String title;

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

  @override
  void initState() {
    super.initState();
    _url.text = widget.initialUrl;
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

  Map<String, String> get _headers => UniversalMediaLink.headers(
        referer: _referer.text,
        userAgent: _userAgent.text,
        cookie: _cookie.text,
      );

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
      if (type.contains('text/html') || type.contains('application/xhtml')) {
        return MediaLinkKind.webPage;
      }
      // Unknown MIME / extensionless CDNs get a native attempt first. If it
      // is actually a provider page, _play() falls back to WebView on failure.
      if (response.statusCode >= 200 && response.statusCode < 500) {
        return MediaLinkKind.direct;
      }
    } catch (_) {
      // Some CDNs block HEAD. Try native playback, then use WebView on failure.
      return MediaLinkKind.direct;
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
    setState(() {
      _busy = true;
      _error = null;
      _web = null;
    });
    _webMode = await _detectKind(uri) == MediaLinkKind.webPage;
    if (!mounted) return;
    if (_webMode) {
      _openWeb(uri);
      return;
    }
    try {
      final controller = VideoPlayerController.networkUrl(
        uri,
        httpHeaders: _headers,
      );
      _video = controller;
      await controller.initialize().timeout(const Duration(seconds: 40));
      if (!mounted) return;
      await controller.play();
      setState(() => _busy = false);
    } catch (e) {
      if (!mounted) return;
      // Some providers label a playable HTML5 stream as a direct URL. Retry it
      // in WebView instead of leaving the user with a dead player screen.
      debugPrint('Universal native playback failed; retrying in WebView: $e');
      _openWeb(uri);
      setState(() {
        _busy = false;
        _error = null;
      });
    }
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
              IconButton(
                tooltip: 'فتح خارج التطبيق',
                onPressed: _openExternal,
                icon: const Icon(Icons.open_in_new),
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
                  ? WebViewWidget(controller: _web!)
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
                    PopupMenuButton<double>(
                      initialValue: _speed,
                      onSelected: (v) {
                        _speed = v;
                        _video!.setPlaybackSpeed(v);
                        setState(() {});
                      },
                      itemBuilder: (_) => <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                          .map((v) => PopupMenuItem(value: v, child: Text('${v}x')))
                          .toList(),
                    ),
                  ]),
                ]),
              ),
          ]),
        ),
      );
}
