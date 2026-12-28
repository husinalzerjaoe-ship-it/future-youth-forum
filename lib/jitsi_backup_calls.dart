import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Audio-only room using Jitsi's WebRTC conference UI inside Android WebView.
/// It intentionally disables camera/video; room names are derived from the
/// private Firestore room id rather than the six-digit invitation code.
class JitsiBackupCallsPage extends StatefulWidget {
  final String? initialRoom;
  const JitsiBackupCallsPage({super.key, this.initialRoom});

  @override
  State<JitsiBackupCallsPage> createState() => _JitsiBackupCallsPageState();
}

class _JitsiBackupCallsPageState extends State<JitsiBackupCallsPage> {
  final AudioRecorder _permissionRecorder = AudioRecorder();
  WebViewController? _controller;
  bool _loading = true;
  String? _error;

  String get _room => (widget.initialRoom ?? '').trim();

  @override
  void initState() {
    super.initState();
    _startAudioRoom();
  }

  Future<void> _startAudioRoom() async {
    if (_room.length < 8 || !RegExp(r'^[A-Za-z0-9_-]{8,100}$').hasMatch(_room)) {
      setState(() { _loading = false; _error = 'رمز غرفة الصوت غير صالح.'; });
      return;
    }
    try {
      final allowed = await _permissionRecorder.hasPermission();
      if (!allowed) throw Exception('يجب السماح باستخدام المايك من إعدادات التطبيق.');
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF090B18))
        ..setNavigationDelegate(NavigationDelegate(
          onPageStarted: (_) { if (mounted) setState(() { _loading = true; _error = null; }); },
          onPageFinished: (_) { if (mounted) setState(() => _loading = false); },
          onWebResourceError: (error) {
            if (mounted) setState(() { _loading = false; _error = error.description; });
          },
        ));
      final platform = controller.platform;
      if (platform is AndroidWebViewController) {
        await platform.setMediaPlaybackRequiresUserGesture(false);
        await platform.setOnPlatformPermissionRequest((request) async {
          if (request.types.isNotEmpty && request.types.every((type) => type.name == 'microphone')) {
            final hasPermission = await _permissionRecorder.hasPermission();
            if (hasPermission) {
              await request.grant();
            } else {
              await request.deny();
            }
          } else {
            await request.deny();
          }
        });
      }
      final uri = Uri.parse(
        'https://meet.jit.si/${Uri.encodeComponent(_room)}'
        '#config.startAudioOnly=true'
        '&config.startWithVideoMuted=true'
        '&config.disableVideo=true'
        '&config.prejoinPageEnabled=false'
        '&config.disableDeepLinking=true'
        '&config.toolbarButtons=["microphone","hangup","chat","participants-pane","tileview","mute-everyone"]',
      );
      await controller.loadRequest(uri);
      if (mounted) setState(() { _controller = controller; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  @override
  void dispose() {
    _permissionRecorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: const Color(0xFF090B18),
      appBar: AppBar(
        title: const Text('غرفة صوتية'),
        actions: [
          IconButton(
            tooltip: 'إعادة الاتصال',
            onPressed: _startAudioRoom,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Expanded(child: Center(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.mic_off, size: 48, color: Colors.white54),
              const SizedBox(height: 12),
              Text('تعذر تشغيل غرفة الصوت: $_error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white)),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _startAudioRoom,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة المحاولة'),
              ),
            ]),
          )))
        else if (_controller != null)
          Expanded(child: WebViewWidget(controller: _controller!))
        else
          const Expanded(child: Center(child: CircularProgressIndicator())),
      ]),
    ),
  );
}
