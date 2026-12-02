import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Accepts ordinary HTTPS/HTTP provider pages, iframe/embed URLs and direct
/// video streams. Provider availability and embedding permissions remain
/// controlled by the provider itself.
bool isSupportedMediaSourceUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      !uri.host.contains(' ');
}

bool isDirectMediaStreamUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !isSupportedMediaSourceUrl(raw)) return false;
  final path = uri.path.toLowerCase();
  final format = (uri.queryParameters['format'] ?? '').toLowerCase();
  return RegExp(r'\.(mp4|m4v|mov|webm|m3u8|mpd)$').hasMatch(path) ||
      ['mp4', 'm3u8', 'hls', 'webm'].contains(format);
}

class UniversalMediaPlayerPage extends StatefulWidget {
  const UniversalMediaPlayerPage({
    super.key,
    required this.url,
    this.title = 'مشغل الروابط',
  });

  final String url;
  final String title;

  @override
  State<UniversalMediaPlayerPage> createState() =>
      _UniversalMediaPlayerPageState();
}

class _UniversalMediaPlayerPageState extends State<UniversalMediaPlayerPage> {
  WebViewController? _web;
  VideoPlayerController? _video;
  bool _loading = true;
  String? _error;
  bool get _direct => isDirectMediaStreamUrl(widget.url);

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final uri = Uri.tryParse(widget.url.trim());
    if (uri == null || !isSupportedMediaSourceUrl(widget.url)) {
      setState(() {
        _loading = false;
        _error = 'الرابط غير صالح. استخدم رابط HTTP أو HTTPS.';
      });
      return;
    }

    if (_direct) {
      final controller = VideoPlayerController.networkUrl(uri);
      _video = controller;
      try {
        await controller.initialize();
        if (!mounted) return;
        setState(() => _loading = false);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'تعذر تشغيل البث المباشر بهذا التنسيق أو أن الخادم منع الوصول.';
        });
      }
      return;
    }

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF000000))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() {
            _loading = true;
            _error = null;
          });
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            setState(() {
              _loading = false;
              _error = 'تعذر تحميل صفحة السيرفر. قد يمنع الموقع العرض داخل التطبيقات.';
            });
          }
        },
        onNavigationRequest: (request) {
          final target = Uri.tryParse(request.url);
          if (target == null ||
              (target.scheme != 'https' && target.scheme != 'http')) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ));
    _web = controller;
    try {
      await controller.loadRequest(uri);
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'تعذر فتح رابط السيرفر.';
      });
    }
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(widget.url.trim());
    if (uri != null && isSupportedMediaSourceUrl(widget.url)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: 'فتح خارج التطبيق',
                onPressed: _openExternal,
                icon: const Icon(Icons.open_in_new),
              ),
            ],
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: _direct
                    ? (_video?.value.isInitialized == true
                        ? Center(
                            child: AspectRatio(
                              aspectRatio: _video!.value.aspectRatio,
                              child: VideoPlayer(_video!),
                            ),
                          )
                        : const SizedBox.shrink())
                    : (_web == null
                        ? const SizedBox.shrink()
                        : WebViewWidget(controller: _web!)),
              ),
              if (_direct && _video?.value.isInitialized == true)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 18,
                  child: Column(
                    children: [
                      VideoProgressIndicator(
                        _video!,
                        allowScrubbing: true,
                        colors: const VideoProgressColors(
                          playedColor: Colors.deepPurpleAccent,
                          bufferedColor: Colors.white54,
                          backgroundColor: Colors.white24,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: _video!,
                        builder: (context, value, _) => IconButton.filled(
                          onPressed: () async {
                            if (value.isPlaying) {
                              await _video!.pause();
                            } else {
                              await _video!.play();
                            }
                            if (mounted) setState(() {});
                          },
                          icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_loading)
                const ColoredBox(
                  color: Colors.black38,
                  child: Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                ),
              if (_error != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Colors.orange, size: 42),
                        const SizedBox(height: 12),
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white)),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _openExternal,
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('جرّب فتحه خارج التطبيق'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}
