import 'package:flutter/material.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';

/// Optional playback fallback for direct HTTP(S) media URLs.
/// This page is deliberately isolated from watch-party synchronization.
class VlcMediaEnginePage extends StatefulWidget {
  const VlcMediaEnginePage({
    super.key,
    required this.url,
    this.title = 'مشغل VLC',
    this.referer = '',
    this.userAgent = '',
  });

  final String url;
  final String title;
  final String referer;
  final String userAgent;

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
      hwAcc: HwAcc.full,
      autoPlay: true,
      options: VlcPlayerOptions(
        http: VlcHttpOptions([
          if (widget.referer.trim().isNotEmpty)
            VlcHttpOptions.httpReferrer(widget.referer.trim()),
          if (widget.userAgent.trim().isNotEmpty)
            VlcHttpOptions.httpUserAgent(widget.userAgent.trim()),
          VlcHttpOptions.httpForwardCookies(true),
        ]),
      ),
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

  Future<void> _showTrackPicker({required bool audio}) async {
    try {
      final tracks = audio
          ? await _controller.getAudioTracks()
          : await _controller.getSpuTracks();
      if (!mounted) return;
      if (tracks.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(audio ? 'لا توجد مسارات صوت إضافية.' : 'لا توجد ترجمات مدمجة.'),
        ));
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(audio ? 'اختيار المسار الصوتي' : 'اختيار الترجمة'),
                ),
                if (!audio)
                  ListTile(
                    leading: const Icon(Icons.subtitles_off),
                    title: const Text('إيقاف الترجمة'),
                    onTap: () async {
                      await _controller.setSpuTrack(-1);
                      if (sheet.mounted) Navigator.pop(sheet);
                    },
                  ),
                ...tracks.entries.map((entry) => ListTile(
                  leading: Icon(audio ? Icons.audiotrack : Icons.subtitles),
                  title: Text(entry.value),
                  onTap: () async {
                    if (audio) {
                      await _controller.setAudioTrack(entry.key);
                    } else {
                      await _controller.setSpuTrack(entry.key);
                    }
                    if (sheet.mounted) Navigator.pop(sheet);
                  },
                )),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل المسارات: $error')),
        );
      }
    }
  }

  Future<void> _addNetworkAudio() async {
    final input = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة مسار صوت من رابط'),
          content: TextField(
            controller: input,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              hintText: 'https://example.com/audio.m4a',
              labelText: 'رابط ملف الصوت',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, input.text.trim()),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    input.dispose();
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !const ['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('رابط المسار الصوتي غير صالح.')),
        );
      }
      return;
    }
    try {
      await _controller.addAudioFromNetwork(uri.toString(), isSelected: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إضافة المسار الصوتي.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذرت إضافة المسار الصوتي: $error')),
        );
      }
    }
  }

  Future<void> _addNetworkSubtitle() async {
    final input = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة ترجمة من رابط'),
          content: TextField(
            controller: input,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              hintText: 'https://example.com/subtitle.srt',
              labelText: 'رابط ملف الترجمة',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, input.text.trim()),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    input.dispose();
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !const ['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('رابط الترجمة غير صالح.')),
        );
      }
      return;
    }
    try {
      await _controller.addSubtitleFromNetwork(uri.toString(), isSelected: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إضافة الترجمة.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذرت إضافة الترجمة: $error')),
        );
      }
    }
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
                        IconButton(
                          tooltip: 'المسار الصوتي',
                          color: Colors.white,
                          onPressed: () => _showTrackPicker(audio: true),
                          icon: const Icon(Icons.audiotrack),
                        ),
                        IconButton(
                          tooltip: 'الترجمات',
                          color: Colors.white,
                          onPressed: () => _showTrackPicker(audio: false),
                          icon: const Icon(Icons.subtitles),
                        ),
                        IconButton(
                          tooltip: 'إضافة ترجمة من رابط',
                          color: Colors.white,
                          onPressed: _addNetworkSubtitle,
                          icon: const Icon(Icons.add_to_queue),
                        ),
                        IconButton(
                          tooltip: 'إضافة مسار صوت من رابط',
                          color: Colors.white,
                          onPressed: _addNetworkAudio,
                          icon: const Icon(Icons.library_music),
                        ),
                      ],
                    ),
                    const Text(
                      'محرك VLC للروابط المباشرة؛ تم تمرير Referer وUser-Agent عند توفرهما. قد تبقى بعض المصادر المحمية غير متاحة.',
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
