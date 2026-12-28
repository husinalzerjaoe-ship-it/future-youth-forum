import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Independent playback backend using libmpv through media_kit.
/// This page deliberately owns its Player lifecycle and does not replace the
/// legacy watch-party player or its synchronization lifecycle.
class MediaKitPlayerPage extends StatefulWidget {
  const MediaKitPlayerPage({
    super.key,
    required this.url,
    this.title = 'MediaKit',
    this.headers = const <String, String>{},
  });

  final String url;
  final String title;
  final Map<String, String> headers;

  @override
  State<MediaKitPlayerPage> createState() => _MediaKitPlayerPageState();
}

class _MediaKitPlayerPageState extends State<MediaKitPlayerPage> {
  late final Player _player;
  late final VideoController _controller;
  StreamSubscription<String>? _errorSubscription;
  String? _error;
  bool _opening = true;
  double _rate = 1.0;
  double _volume = 100.0;

  @override
  void initState() {
    super.initState();
    MediaKit.ensureInitialized();
    _player = Player();
    _controller = VideoController(_player);
    _errorSubscription = _player.stream.error.listen((message) {
      if (mounted) setState(() => _error = message);
    });
    _open();
  }

  Future<void> _open() async {
    try {
      await _player.open(
        Media(widget.url, httpHeaders: widget.headers),
      );
      if (mounted) setState(() => _opening = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _opening = false;
          _error = error.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _errorSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  String _trackLabel(dynamic track, int index) {
    final title = (track.title ?? '').toString().trim();
    final language = (track.language ?? '').toString().trim();
    final details = [title, language].where((value) => value.isNotEmpty).join(' • ');
    return details.isEmpty ? 'مسار ${index + 1}' : details;
  }

  Future<void> _askForExternalTrack({required bool subtitle}) async {
    final urlController = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(subtitle ? 'إضافة ترجمة خارجية' : 'إضافة مسار صوت خارجي'),
          content: TextField(
            controller: urlController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              hintText: 'https://…',
              labelText: 'رابط الملف',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, urlController.text.trim()),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    urlController.dispose();
    if (url == null || url.isEmpty || !mounted) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      setState(() => _error = 'رابط المسار غير صالح.');
      return;
    }
    try {
      if (subtitle) {
        await _player.setSubtitleTrack(
          SubtitleTrack.uri(url, title: 'ترجمة خارجية'),
        );
      } else {
        await _player.setAudioTrack(
          AudioTrack.uri(url, title: 'صوت خارجي'),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _showAudioTracks(Tracks tracks) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('مسار الصوت', style: TextStyle(fontWeight: FontWeight.bold))),
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: const Text('تلقائي'),
                onTap: () async {
                  await _player.setAudioTrack(AudioTrack.auto());
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              ),
              ...tracks.audio.asMap().entries.map((entry) => ListTile(
                leading: const Icon(Icons.audiotrack),
                title: Text(_trackLabel(entry.value, entry.key)),
                onTap: () async {
                  await _player.setAudioTrack(entry.value);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              )),
              ListTile(
                leading: const Icon(Icons.add_link),
                title: const Text('إضافة رابط صوت خارجي'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _askForExternalTrack(subtitle: false);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showVideoTracks(Tracks tracks) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('جودة / مسار الفيديو', style: TextStyle(fontWeight: FontWeight.bold))),
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: const Text('تلقائي'),
                onTap: () async {
                  await _player.setVideoTrack(VideoTrack.auto());
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              ),
              ...tracks.video.asMap().entries.map((entry) => ListTile(
                leading: const Icon(Icons.high_quality),
                title: Text(_trackLabel(entry.value, entry.key)),
                onTap: () async {
                  await _player.setVideoTrack(entry.value);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSubtitleTracks(Tracks tracks) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('الترجمة', style: TextStyle(fontWeight: FontWeight.bold))),
              ListTile(
                leading: const Icon(Icons.subtitles_off),
                title: const Text('إيقاف الترجمة'),
                onTap: () async {
                  await _player.setSubtitleTrack(SubtitleTrack.no());
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: const Text('تلقائي'),
                onTap: () async {
                  await _player.setSubtitleTrack(SubtitleTrack.auto());
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              ),
              ...tracks.subtitle.asMap().entries.map((entry) => ListTile(
                leading: const Icon(Icons.subtitles),
                title: Text(_trackLabel(entry.value, entry.key)),
                onTap: () async {
                  await _player.setSubtitleTrack(entry.value);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                },
              )),
              ListTile(
                leading: const Icon(Icons.add_link),
                title: const Text('إضافة ترجمة خارجية SRT / VTT'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _askForExternalTrack(subtitle: true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _time(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) => Directionality(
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
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Video(
                            controller: _controller,
                            subtitleViewConfiguration: const SubtitleViewConfiguration(
                              style: TextStyle(
                                fontSize: 22,
                                color: Colors.white,
                                backgroundColor: Color(0xCC000000),
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                              padding: EdgeInsets.all(18),
                            ),
                          ),
                        ),
                      ),
                      if (_opening) const CircularProgressIndicator(),
                      if (_error != null)
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Material(
                            color: const Color(0xCC7A1E2C),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Text(
                                'مشكلة بالمشغّل: $_error',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: _player.stream.position,
                  initialData: _player.state.position,
                  builder: (context, positionSnapshot) {
                    final position = positionSnapshot.data ?? Duration.zero;
                    final duration = _player.state.duration;
                    final max = duration.inMilliseconds > 0
                        ? duration.inMilliseconds.toDouble()
                        : 1.0;
                    final value = position.inMilliseconds
                        .clamp(0, max.round()).toDouble();
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: Column(
                        children: [
                          Slider(
                            min: 0,
                            max: max,
                            value: value,
                            onChanged: duration == Duration.zero
                                ? null
                                : (next) => _player.seek(
                                      Duration(milliseconds: next.round()),
                                    ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_time(position), style: const TextStyle(color: Colors.white70)),
                              Text(_time(duration), style: const TextStyle(color: Colors.white70)),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
                StreamBuilder<Tracks>(
                  stream: _player.stream.tracks,
                  initialData: _player.state.tracks,
                  builder: (context, snapshot) {
                    final tracks = snapshot.data ?? _player.state.tracks;
                    return Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        StreamBuilder<bool>(
                          stream: _player.stream.playing,
                          initialData: _player.state.playing,
                          builder: (context, playing) => IconButton(
                            tooltip: playing.data == true ? 'إيقاف مؤقت' : 'تشغيل',
                            color: Colors.white,
                            iconSize: 34,
                            onPressed: () => _player.playOrPause(),
                            icon: Icon(playing.data == true ? Icons.pause_circle : Icons.play_circle),
                          ),
                        ),
                        IconButton(
                          tooltip: 'رجوع 10 ثوانٍ',
                          color: Colors.white,
                          onPressed: () => _player.seek(
                            _player.state.position - const Duration(seconds: 10),
                          ),
                          icon: const Icon(Icons.replay_10),
                        ),
                        IconButton(
                          tooltip: 'تقديم 10 ثوانٍ',
                          color: Colors.white,
                          onPressed: () => _player.seek(
                            _player.state.position + const Duration(seconds: 10),
                          ),
                          icon: const Icon(Icons.forward_10),
                        ),
                        PopupMenuButton<double>(
                          tooltip: 'سرعة التشغيل',
                          color: const Color(0xFF242424),
                          onSelected: (value) async {
                            _rate = value;
                            await _player.setRate(value);
                            if (mounted) setState(() {});
                          },
                          itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                              .map((value) => PopupMenuItem(
                                    value: value,
                                    child: Text('${value}x', style: const TextStyle(color: Colors.white)),
                                  ))
                              .toList(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                            child: Text('${_rate}x', style: const TextStyle(color: Colors.white)),
                          ),
                        ),
                        IconButton(
                          tooltip: 'جودة الفيديو',
                          color: Colors.white,
                          onPressed: () => _showVideoTracks(tracks),
                          icon: const Icon(Icons.high_quality),
                        ),
                        IconButton(
                          tooltip: 'مسارات الصوت',
                          color: Colors.white,
                          onPressed: () => _showAudioTracks(tracks),
                          icon: const Icon(Icons.audiotrack),
                        ),
                        IconButton(
                          tooltip: 'الترجمة',
                          color: Colors.white,
                          onPressed: () => _showSubtitleTracks(tracks),
                          icon: const Icon(Icons.subtitles),
                        ),
                      ],
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  child: Row(
                    children: [
                      const Icon(Icons.volume_down, color: Colors.white70),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: 100,
                          value: _volume.clamp(0, 100),
                          onChanged: (value) {
                            setState(() => _volume = value);
                            _player.setVolume(value);
                          },
                        ),
                      ),
                      const Icon(Icons.volume_up, color: Colors.white70),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
