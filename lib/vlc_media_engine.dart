import 'package:flutter/material.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';

/// Optional playback fallback for direct HTTP(S) media URLs.
/// This page is deliberately isolated from watch-party synchronization.
class VlcMediaEnginePage extends StatefulWidget {
  const VlcMediaEnginePage({
    super.key,
    required this.url,
    this.title = 'مشغل VLC',
  });

  final String url;
  final String title;

  @override
  State<VlcMediaEnginePage> createState() => _VlcMediaEnginePageState();
}

class _VlcMediaEnginePageState extends State<VlcMediaEnginePage> {
  late final VlcPlayerController _controller;
  double _speed = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = VlcPlayerController.network(
      widget.url,
      hwAcc: HwAcc.FULL,
      autoPlay: true,
      options: VlcPlayerOptions(),
    )..addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_refresh);
    _controller.stopRendererScanning();
    _controller.dispose();
    super.dispose();
  }

  String _time(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  Future<void> _seek(Duration delta) async {
    final value = _controller.value;
    final next = value.position + delta;
    final bounded = next < Duration.zero
        ? Duration.zero
        : (value.duration > Duration.zero && next > value.duration
            ? value.duration
            : next);
    await _controller.seekTo(bounded);
  }

  @override
  Widget build(BuildContext context) {
    final value = _controller.value;
    final ratio = value.aspectRatio > 0 ? value.aspectRatio : 16 / 9;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(widget.title),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: ratio,
                    child: VlcPlayer(
                      controller: _controller,
                      aspectRatio: ratio,
                      placeholder: const Center(
                        child: CircularProgressIndicator(),
                      ),
                    ),
                  ),
                ),
              ),
              if (value.hasError)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'تعذر تشغيل المصدر بهذا المحرك: ${value.errorDescription}',
                    style: const TextStyle(color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (value.isBuffering)
                const LinearProgressIndicator(minHeight: 2),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          _time(value.position),
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const Spacer(),
                        Text(
                          _time(value.duration),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                    Slider(
                      value: value.duration.inMilliseconds <= 0
                          ? 0
                          : value.position.inMilliseconds
                              .clamp(0, value.duration.inMilliseconds)
                              .toDouble(),
                      max: value.duration.inMilliseconds <= 0
                          ? 1
                          : value.duration.inMilliseconds.toDouble(),
                      onChanged: value.duration <= Duration.zero
                          ? null
                          : (position) => _controller.seekTo(
                                Duration(milliseconds: position.round()),
                              ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          color: Colors.white,
                          onPressed: () => _seek(const Duration(seconds: 10)),
                          icon: const Icon(Icons.forward_10),
                        ),
                        IconButton(
                          color: Colors.white,
                          iconSize: 38,
                          onPressed: () => value.isPlaying
                              ? _controller.pause()
                              : _controller.play(),
                          icon: Icon(value.isPlaying
                              ? Icons.pause_circle
                              : Icons.play_circle),
                        ),
                        IconButton(
                          color: Colors.white,
                          onPressed: () => _seek(const Duration(seconds: -10)),
                          icon: const Icon(Icons.replay_10),
                        ),
                        PopupMenuButton<double>(
                          initialValue: _speed,
                          color: Colors.grey.shade900,
                          onSelected: (speed) {
                            setState(() => _speed = speed);
                            _controller.setPlaybackSpeed(speed);
                          },
                          itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                              .map((speed) => PopupMenuItem<double>(
                                    value: speed,
                                    child: Text(
                                      '${speed}x',
                                      style: const TextStyle(color: Colors.white),
                                    ),
                                  ))
                              .toList(),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              '${_speed}x',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Text(
                      'محرك بديل للروابط المباشرة فقط؛ بعض المصادر التي تتطلب Referer أو Cookies قد لا تعمل.',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
