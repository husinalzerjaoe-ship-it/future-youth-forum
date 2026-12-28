import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState;
import 'package:crypto/crypto.dart' as crypto;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'package:media_kit/media_kit.dart' hide PlayerState;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:ijkplayer_flutter_sdk/ijkplayer_flutter_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_player/youtube_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'universal_media_player.dart';
import 'media_upload_service.dart';
import 'native_webrtc_audio_room.dart';

const _watchBrand = Color(0xFF6554D9);
final _watchDb = FirebaseFirestore.instance;

class WatchPartyLobbyPage extends StatefulWidget {
  final String? initialUrl;
  final String? initialName;
  final bool cinemaMode;
  final bool forceDirect;
  const WatchPartyLobbyPage({super.key, this.initialUrl, this.initialName, this.cinemaMode = false, this.forceDirect = false});
  @override State<WatchPartyLobbyPage> createState() => _WatchPartyLobbyPageState();
}

class _WatchPartyLobbyPageState extends State<WatchPartyLobbyPage> {
  late final TextEditingController _url;
  late final TextEditingController _name;
  final _roomPassword = TextEditingController();
  bool _creating = false;
  bool _privateRoom = false;
  bool _passwordProtected = false;
  String _playerMode = 'auto';
  final Set<String> _invitedUids = <String>{};
  String? _error;
  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: widget.initialUrl ?? '');
    _name = TextEditingController(text: widget.initialName ?? 'غرفة مشاهدة');
    _privateRoom = widget.cinemaMode;
    _passwordProtected = widget.cinemaMode;
  }

  @override
  void dispose() { _url.dispose(); _name.dispose(); _roomPassword.dispose(); super.dispose(); }

  Future<void> _chooseFriends() async {
    final profiles = await _watchDb.collection('publicProfiles').limit(100).get();
    if (!mounted) return;
    final chosen = Set<String>.from(_invitedUids);
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, updateSheet) =>
        Directionality(textDirection: TextDirection.rtl, child: SafeArea(
          child: SizedBox(height: MediaQuery.of(sheetContext).size.height * .65,
            child: Column(children: [
              const Padding(padding: EdgeInsets.all(14), child: Text('اختَر أصدقاء الغرفة الخاصة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
              Expanded(child: ListView(children: profiles.docs.where((p) => p.id != _uid).map((p) {
                final d = p.data();
                final selected = chosen.contains(p.id);
                final photo = (d['photoUrl'] ?? '').toString();
                return CheckboxListTile(
                  value: selected,
                  secondary: CircleAvatar(backgroundImage: photo.startsWith('http') ? NetworkImage(photo) : null,
                    child: !photo.startsWith('http') ? const Icon(Icons.person) : null),
                  title: Text((d['name'] ?? 'عضو').toString()),
                  onChanged: (value) => updateSheet(() {
                    if (value == true) chosen.add(p.id); else chosen.remove(p.id);
                  }),
                );
              }).toList())),
              Padding(padding: const EdgeInsets.all(12), child: FilledButton(
                onPressed: () { _invitedUids..clear()..addAll(chosen); Navigator.pop(sheetContext); if (mounted) setState(() {}); },
                child: Text('تأكيد الاختيار (${chosen.length})'),
              )),
            ]),
          ),
        )),
      ),
    );
  }

  Future<void> _createRoom() async {
    final raw = _url.text.trim();
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || !['http', 'https'].contains(uri.scheme)) {
      setState(() => _error = 'أدخل رابط فيديو صحيح يبدأ بـ https://');
      return;
    }
    final videoId = YoutubePlayerController.convertUrlToId(raw);
    final path = uri.path.toLowerCase();
    final isDirect = path.endsWith('.mp4') || path.endsWith('.m3u8') ||
        path.endsWith('.m4v') || path.endsWith('.mov') || path.endsWith('.webm');
    final sourceType = _playerMode == 'server' ? 'web' : videoId != null ? 'youtube' : (widget.forceDirect || isDirect || UniversalMediaLink.classify(raw)==MediaLinkKind.direct) ? 'direct' : 'web';
    if (_passwordProtected && _roomPassword.text.trim().length < 4) {
      setState(() => _error = 'كلمة المرور لازم تكون 4 أحرف على الأقل.');
      return;
    }
    final passwordSalt = _passwordProtected
        ? List<int>.generate(16, (_) => Random.secure().nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join()
        : null;
    final passwordHash = _passwordProtected
        ? crypto.sha256.convert(utf8.encode('$passwordSalt|${_roomPassword.text.trim()}')).toString()
        : null;
    setState(() { _creating = true; _error = null; });
    try {
      final roomCode = (100000 + Random.secure().nextInt(900000)).toString();
      final ref = await _watchDb.collection('watchRooms').add({
        'roomCode': roomCode,
        'name': _name.text.trim().isEmpty ? 'غرفة مشاهدة' : _name.text.trim(),
        'roomType': widget.cinemaMode ? 'cinema' : 'watch',
        if (widget.cinemaMode) 'contentTitle': _name.text.trim(),
        'url': raw,
        'masterUrl': raw,
        'selectedQuality': 'تلقائي',
        'sourceType': sourceType,
        'playerMode': _playerMode,
        if (videoId != null) 'videoId': videoId,
        'hostUid': _uid,
        'visibility': _privateRoom ? 'private' : 'public',
        'invitedUids': _privateRoom ? <String>{_uid, ..._invitedUids}.toList() : <String>[],
        'passwordProtected': _passwordProtected && _privateRoom,
        if (_passwordProtected && _privateRoom) 'passwordSalt': passwordSalt,
        if (_passwordProtected && _privateRoom) 'passwordHash': passwordHash,
        'status': 'paused',
        'positionSeconds': 0,
        'playbackSpeed': 1.0,
        'updatedAt': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'active': true,
      });
      if (_privateRoom && _invitedUids.isNotEmpty) {
        final me = await _watchDb.collection('publicProfiles').doc(_uid).get();
        final actorName = (me.data()?['name'] ?? FirebaseAuth.instance.currentUser?.displayName ?? 'صديق').toString();
        for (final friendUid in _invitedUids) {
          await _watchDb.collection('notifications').add({
            'recipientId': friendUid, 'actorId': _uid, 'actorName': actorName,
            'type': 'message', 'text': 'دعاك إلى غرفة مشاهدة خاصة: ${_name.text.trim().isEmpty ? 'غرفة مشاهدة' : _name.text.trim()}',
            'read': false, 'targetType': 'watchRoom', 'targetId': ref.id,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('غرفتك جاهزة 🎬'),
          content: SelectableText('رمز الغرفة: ' + roomCode + '\n' + (_privateRoom ? 'شارك الرمز وكلمة المرور مع الأصدقاء الذين دعوتهم فقط.' : 'شارك الرمز مع أصدقائك حتى ينضمون للمشاهدة.')),
          actions: [
            TextButton.icon(onPressed: () { Clipboard.setData(ClipboardData(text: roomCode)); Navigator.pop(dialogContext); },
              icon: const Icon(Icons.copy), label: const Text('نسخ الرمز')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('متابعة')),
          ],
        )));
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPartyRoomPage(roomId: ref.id)));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إنشاء الغرفة. تأكد من نشر قواعد Firestore.');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('المشاهدة الجماعية')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('أنشئ غرفة وشاهدوا معاً', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('يدعم YouTube وروابط الفيديو المباشرة وصفحات السيرفر. نحاول مزامنة مشغلات HTML5 داخل صفحات المواقع؛ بعض المشغلات المحمية أو داخل iframe خارجي قد لا تسمح بالتحكم.'),
            const SizedBox(height: 12),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم الغرفة', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'رابط يوتيوب أو فيديو تملكه/مصرّح بمشاركته', hintText: 'https://', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _playerMode,
              decoration: const InputDecoration(
                labelText: 'اختَر مشغّل الغرفة',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.video_settings_rounded),
              ),
              items: const [
                DropdownMenuItem(value: 'auto', child: Text('تلقائي — الأنسب للرابط')),
                DropdownMenuItem(value: 'native', child: Text('المشغّل الاعتيادي داخل التطبيق')),
                DropdownMenuItem(value: 'server', child: Text('مشغّل صفحة السيرفر داخل التطبيق')),
              ],
              onChanged: (value) => setState(() => _playerMode = value ?? 'auto'),
            ),
            const SizedBox(height: 4),
            const Text('اختيار صفحة السيرفر يفتح الموقع نفسه داخل الغرفة. الاختيار الاعتيادي يستخدم مشغّل الفيديو المباشر عندما يتوفر رابط فيديو صالح.',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero, value: _privateRoom,
              title: const Text('غرفة خاصة للأصدقاء'),
              subtitle: const Text('لا تظهر للعامة؛ فقط أنت والأصدقاء الذين تختارهم'),
              onChanged: (value) => setState(() { _privateRoom = value; if (!value) { _invitedUids.clear(); _passwordProtected = false; _roomPassword.clear(); } }),
            ),
            if (_privateRoom) SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _passwordProtected,
              title: const Text('حماية الغرفة بكلمة مرور'),
              subtitle: const Text('الدخول للمدعوين فقط، ويحتاجون كلمة المرور أيضاً'),
              onChanged: (value) => setState(() { _passwordProtected = value; if (!value) _roomPassword.clear(); }),
            ),
            if (_privateRoom && _passwordProtected) Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(controller: _roomPassword, obscureText: true, maxLength: 64,
                decoration: const InputDecoration(labelText: 'كلمة مرور الغرفة (4 أحرف على الأقل)', border: OutlineInputBorder(), counterText: '')),
            ),
            if (_privateRoom) OutlinedButton.icon(
              onPressed: _chooseFriends, icon: const Icon(Icons.group_add),
              label: Text('اختيار الأصدقاء (${_invitedUids.length})'),
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: _creating ? null : _createRoom, icon: const Icon(Icons.play_circle_fill), label: Text(_creating ? 'جارٍ الإنشاء...' : 'إنشاء غرفة وتشغيل الفيديو')),
          ],
        ))),
        const SizedBox(height: 12),
        _RoomCodeJoinCard(onJoin: (code) async {
          try {
            // Public rooms remain joinable by code. Private rooms can be found
            // only by a signed-in host/invitee; _enterRoom then asks for the
            // room password when the host enabled it.
            final publicFound = await _watchDb.collection('watchRooms')
              .where('roomCode', isEqualTo: code)
              .where('visibility', isEqualTo: 'public')
              .limit(1).get();
            if (publicFound.docs.isNotEmpty) {
              if (context.mounted) Navigator.push(context, MaterialPageRoute(
                builder: (_) => WatchPartyRoomPage(roomId: publicFound.docs.first.id)));
              return;
            }
            final privateFound = await _watchDb.collection('watchRooms')
              .where('roomCode', isEqualTo: code)
              .where('invitedUids', arrayContains: _uid)
              .limit(1).get();
            if (privateFound.docs.isEmpty) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('ما لقينا غرفة بهذا الرمز، أو أن صاحبها ما دعاك إلها.')));
              return;
            }
            if (context.mounted) Navigator.push(context, MaterialPageRoute(
              builder: (_) => WatchPartyRoomPage(roomId: privateFound.docs.first.id)));
          } catch (error) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('تعذر البحث عن الغرفة: $error')));
          }
        }),
        const SizedBox(height: 12),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _watchDb.collection('watchRooms')
            .where('active', isEqualTo: true)
            .where('invitedUids', arrayContains: _uid)
            .limit(40).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const SizedBox.shrink();
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) return const SizedBox.shrink();
            final docs = snapshot.data!.docs;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 4),
                child: Text('غرفك الخاصة والدعوات 🔒', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              ...docs.map((doc) {
                final d = doc.data();
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.lock_rounded)),
                    title: Text(d['name'] as String? ?? 'غرفة خاصة'),
                    subtitle: Text('رمز: ${d['roomCode'] ?? '—'} • دعوة خاصة'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => WatchPartyRoomPage(roomId: doc.id))),
                  ),
                );
              }),
            ]);
          },
        ),
        const Text('الغرف المباشرة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _watchDb.collection('watchRooms').where('active', isEqualTo: true).where('visibility', isEqualTo: 'public').limit(40).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Padding(padding: EdgeInsets.all(12), child: Text('تعذر تحميل الغرف. تحقق من قواعد Firestore.'));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final docs = snapshot.data!.docs;
            if (docs.isEmpty) return const Padding(padding: EdgeInsets.all(12), child: Text('ماكو غرف حالياً. أنشئ أول غرفة مشاهدة.'));
            return Column(children: docs.map((doc) {
              final d = doc.data();
              return Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.live_tv)),
                title: Text(d['name'] as String? ?? 'غرفة مشاهدة'),
                subtitle: Text('رمز: ${d['roomCode'] ?? '—'} • ' + (d['sourceType'] == 'youtube' ? 'YouTube' : 'بث مباشر / فيديو') + ' • ' + (d['status'] == 'playing' ? 'يعمل الآن' : 'متوقف')),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPartyRoomPage(roomId: doc.id))),
              ));
            }).toList());
          },
        ),
      ]),
    ),
  );
}

class WatchPartyRoomPage extends StatefulWidget {
  final String roomId;
  const WatchPartyRoomPage({super.key, required this.roomId});
  @override State<WatchPartyRoomPage> createState() => _WatchPartyRoomPageState();
}

class _WatchPartyRoomPageState extends State<WatchPartyRoomPage> with WidgetsBindingObserver {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roomSub;
  StreamSubscription<YoutubePlayerValue>? _ytSub;
  VideoPlayerController? _video;
  Player? _mediaKitPlayer;
  VideoController? _mediaKitVideo;
  FlutterIjkPlayer? _ijkPlayer;
  StreamSubscription<String>? _mediaKitErrorSub;
  String? _loadedEngine;
  YoutubePlayerController? _youtube;
  WebViewController? _web;
  bool _webReady=false,_webVideoDetected=false,_webIsPlaying=false;
  bool _webFullscreenActive=false;
  bool _autoFullscreenOpened=false;
  double _webPosition=0,_webDuration=0;
  Timer? _syncTimer;
  Timer? _playerControlsTimer;
  bool _showPlayerControls = true;
  String? _loadedUrl;
  String? _loadedResolvedUrl;
  String? _pendingResolvedStreamUrl;
  String? _error;
  bool _applyingRemote = false;
  bool _busy = false;
  bool _viewerPlaybackUnlocked = false;
  Map<String, dynamic> _room = {};
  final _chatText = TextEditingController();
  final _roomPicker = ImagePicker();
  final _roomRecorder = AudioRecorder();
  final _roomVoicePlayer = AudioPlayer();
  bool _recordingRoomVoice = false;
  DateTime? _roomVoiceStarted;
  String? _roomVoicePath;
  bool _sendingChat = false;
  double _playbackSpeed = 1.0;
  List<Map<String, String>> _qualityOptions = <Map<String, String>>[];
  String _selectedQuality = 'تلقائي';
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  bool get _isHost => _room['hostUid'] == _uid;
  bool get _isYoutube => _room['sourceType'] == 'youtube';
  bool get _isShaka => _loadedEngine == 'shaka' && _web != null;


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _enterRoom();
    _playerControlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _showPlayerControls = false);
    });
  }

  Future<void> _enterRoom() async {
    try {
      final first = await _watchDb.collection('watchRooms').doc(widget.roomId).get();
      if (!first.exists) throw StateError('الغرفة غير موجودة.');
      final data = first.data() ?? <String, dynamic>{};
      if (data['active'] == false) throw StateError('الغرفة مغلقة.');
      if (data['passwordProtected'] == true && data['hostUid'] != _uid) {
        final passController = TextEditingController();
        final entered = await showDialog<String>(context: context, barrierDismissible: false,
          builder: (dialogContext) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
            title: const Text('غرفة محمية بكلمة مرور'),
            content: TextField(controller: passController, obscureText: true, autofocus: true,
              decoration: const InputDecoration(labelText: 'أدخل كلمة المرور', border: OutlineInputBorder()),
              onSubmitted: (value) => Navigator.pop(dialogContext, value)),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, passController.text), child: const Text('دخول'))],
          )));
        passController.dispose();
        if (entered == null) { if (mounted) Navigator.pop(context); return; }
        final salt = (data['passwordSalt'] ?? '').toString();
        final expected = (data['passwordHash'] ?? '').toString();
        final actual = crypto.sha256.convert(utf8.encode('${salt}|${entered.trim()}')).toString();
        if (salt.isEmpty || expected.isEmpty || actual != expected) {
          if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('كلمة المرور غير صحيحة.'))); Navigator.pop(context); }
          return;
        }
      }
      await _joinRoom();
      if (!mounted) return;
      setState(() => _room = data);
      _attachRoomListener();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    }
  }


  void _attachRoomListener() {
    _roomSub?.cancel();
    _roomSub = _watchDb.collection('watchRooms').doc(widget.roomId).snapshots().listen((snap) {
      if (!snap.exists) {
        if (mounted) setState(() => _error = 'الغرفة لم تعد موجودة.');
        return;
      }
      final updated = snap.data()!;
      final changed = updated['url'] != _loadedUrl || (updated['resolvedStreamUrl'] ?? '') != (_loadedResolvedUrl ?? '') || (updated['playerEngine'] ?? 'media3') != (_loadedEngine ?? 'media3');
      if (mounted) setState(() { _room = updated; _error = null; });
      if (changed) { _setupPlayer(updated); } else { _applyRemoteState(updated); }
    }, onError: (_) {
      if (mounted) setState(() => _error = 'انقطع الاتصال بالغرفة. اضغط إعادة الاتصال للمحاولة.');
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _recoverRoomConnection();
  }

  Future<void> _recoverRoomConnection() async {
    try {
      final snap = await _watchDb.collection('watchRooms').doc(widget.roomId)
          .get(const GetOptions(source: Source.server));
      if (!snap.exists) {
        if (mounted) setState(() => _error = 'الغرفة لم تعد موجودة.');
        return;
      }
      final latest = snap.data()!;
      if (latest['active'] == false) {
        if (mounted) setState(() => _error = 'الغرفة مغلقة.');
        return;
      }
      final changed = latest['url'] != _loadedUrl || (latest['resolvedStreamUrl'] ?? '') != (_loadedResolvedUrl ?? '') || (latest['playerEngine'] ?? 'media3') != (_loadedEngine ?? 'media3');
      if (mounted) setState(() { _room = latest; _error = null; });
      if (changed) { await _setupPlayer(latest); } else { await _applyRemoteState(latest); }
      _attachRoomListener();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر استرجاع الاتصال. تحقق من الإنترنت ثم أعد المحاولة.');
    }
  }

  Future<void> _joinRoom() async {
    try {
      final profile = await _watchDb.collection('publicProfiles').doc(_uid).get();
      final data = profile.data() ?? {};
      await _watchDb.collection('watchRooms').doc(widget.roomId)
          .collection('participants').doc(_uid).set({
        'uid': _uid,
        'name': data['name'] ?? FirebaseAuth.instance.currentUser?.displayName ?? 'عضو',
        'photoUrl': data['photoUrl'] ?? '',
        'joinedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تسجيل حضورك في الغرفة. تحقق من قواعد Firestore.');
    }
  }

  Future<void> _setupPlayer(Map<String, dynamic> data) async {
    _syncTimer?.cancel();
    _viewerPlaybackUnlocked = false;
    _autoFullscreenOpened=false;
    _webFullscreenActive=false;
    await _ytSub?.cancel();
    _youtube?.close();
    await _video?.dispose();
    await _mediaKitErrorSub?.cancel();
    await _mediaKitPlayer?.dispose();
    _mediaKitPlayer = null; _mediaKitVideo = null;
    await _ijkPlayer?.release();
    _ijkPlayer = null;
    _youtube = null; _video = null; _web=null; _webReady=false; _webVideoDetected=false; _webIsPlaying=false; _webPosition=0; _webDuration=0;
    final url = data['url'] as String? ?? '';
    _loadedUrl = url;
    final resolvedStreamUrl = (data['resolvedStreamUrl'] ?? '').toString().trim();
    _loadedResolvedUrl = resolvedStreamUrl;
    _pendingResolvedStreamUrl = null;
    _selectedQuality = (data['selectedQuality'] ?? 'تلقائي').toString();
    _playbackSpeed = (data['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
    _qualityOptions = <Map<String, String>>[];
    final master = (data['masterUrl'] ?? url).toString();
    final qualityCandidate = resolvedStreamUrl.isNotEmpty ? resolvedStreamUrl : master;
    final qualityUri = Uri.tryParse(qualityCandidate);
    final qualityPath = qualityUri?.path.toLowerCase() ?? '';
    final looksLikeHls = qualityPath.endsWith('.m3u8') ||
        qualityPath.contains('.m3u8/') ||
        (qualityUri?.queryParameters.values.any((v) => v.toLowerCase() == 'm3u8') ?? false);
    if (qualityCandidate.startsWith('http') && looksLikeHls) {
      _qualityOptions = await _discoverHlsQualities(qualityCandidate);
    } else if (qualityCandidate.startsWith('http')) {
      // Some providers use extensionless manifest URLs; accept HLS MIME types.
      try {
        final probe = await http.head(Uri.parse(qualityCandidate))
            .timeout(const Duration(seconds: 8));
        final mime = (probe.headers['content-type'] ?? '').toLowerCase();
        if (mime.contains('mpegurl') || mime.contains('vnd.apple.mpegurl')) {
          _qualityOptions = await _discoverHlsQualities(qualityCandidate);
        }
      } catch (_) {}
    }
    final playerMode = (data['playerMode'] ?? 'auto').toString();
    final playerEngine = (data['playerEngine'] ?? 'media3').toString();
    _loadedEngine = playerEngine;
    final engineUrl = data['sourceType'] == 'web' ? resolvedStreamUrl : url;
    if (playerEngine == 'ijk' && engineUrl.startsWith('http') &&
        data['sourceType'] != 'youtube') {
      try {
        final uri = Uri.tryParse(engineUrl);
        if (uri == null || !uri.hasAuthority ||
            !const ['http', 'https'].contains(uri.scheme)) {
          throw StateError('رابط المصدر غير صالح لمحرك IJK.');
        }
        _ijkPlayer = FlutterIjkPlayer(name: 'LoveVerseWatchRoom');
        await _ijkPlayer!.setDataSource(engineUrl);
        await _ijkPlayer!.prepareAsync();
        await _ijkPlayer!.setSpeed(_playbackSpeed);
        if (_isHost && data['status'] == 'playing') {
          await _ijkPlayer!.start();
        }
        if (!mounted) return;
        setState(() => _error = null);
        if (!_isHost) await _applyRemoteState(data);
        _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) => _publishCurrentPosition());
        return;
      } catch (error) {
        await _ijkPlayer?.release();
        _ijkPlayer = null;
        if (mounted) setState(() => _error = 'تعذر تشغيل IJK؛ سنحوّل تلقائياً إلى مشغل التطبيق: $error');
        // A failed optional IJK initialization must not strand the room.
        // Continue into the native Media3/video_player fallback below.
      }
    }
    if ((playerEngine == 'mpv' || playerEngine == 'mediaKit') &&
        engineUrl.startsWith('http') && data['sourceType'] != 'youtube') {
      try {
        MediaKit.ensureInitialized();
        final engineUri = Uri.tryParse(engineUrl);
        if (engineUri == null || !engineUri.hasAuthority ||
            !const ['http', 'https'].contains(engineUri.scheme)) {
          throw StateError('رابط المصدر غير صالح لمحرك MPV.');
        }
        _mediaKitPlayer = Player();
        _mediaKitVideo = VideoController(_mediaKitPlayer!);
        _mediaKitErrorSub = _mediaKitPlayer!.stream.error.listen((message) {
          if (mounted) setState(() => _error = 'خطأ بمحرك MPV: $message');
        });
        final referer = (data['streamReferer'] ?? '').toString();
        await _mediaKitPlayer!.open(Media(engineUrl, httpHeaders: {
          if (referer.isNotEmpty) 'Referer': referer,
        }));
        await _mediaKitPlayer!.setRate(_playbackSpeed);
        if (_isHost && data['status'] != 'playing') {
          await _mediaKitPlayer!.pause();
        }
        if (!mounted) return;
        setState(() => _error = null);
        if (!_isHost) await _applyRemoteState(data);
        _syncTimer = Timer.periodic(const Duration(seconds: 2), (_) => _publishCurrentPosition());
        return;
      } catch (error) {
        await _mediaKitErrorSub?.cancel();
        await _mediaKitPlayer?.dispose();
        _mediaKitPlayer = null;
        _mediaKitVideo = null;
        if (mounted) setState(() => _error = 'تعذر تشغيل MPV، جرّب Media3: $error');
        return;
      }
    }
    if (playerEngine == 'shaka' && engineUrl.startsWith('http') &&
        data['sourceType'] != 'youtube') {
      try {
        final uri = Uri.tryParse(engineUrl);
        if (uri == null || !uri.hasAuthority ||
            !const ['http', 'https'].contains(uri.scheme)) {
          throw StateError('رابط المصدر غير صالح لمحرك Shaka.');
        }
        final path = uri.path.toLowerCase();
        var isHlsOrDash = path.endsWith('.m3u8') || path.endsWith('.mpd');
        // Tokenized providers sometimes hide the manifest extension.
        if (!isHlsOrDash) {
          try {
            final probe = await http.head(uri).timeout(const Duration(seconds: 10));
            final mime = (probe.headers['content-type'] ?? '').toLowerCase();
            isHlsOrDash = mime.contains('mpegurl') || mime.contains('dash+xml') || mime.contains('vnd.apple.mpegurl');
          } catch (_) {}
        }
        if (!isHlsOrDash) {
          throw StateError('Shaka يحتاج رابط manifest مباشر HLS أو DASH (m3u8/mpd)، أو رابطاً يعيد MIME مناسباً. رابط صفحة الفيلم العادي غير كافٍ.');
        }
        final controller = WebViewController();
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.addJavaScriptChannel('LoveVerseSync', onMessageReceived: (message) {
          try {
            final payload = jsonDecode(message.message);
            if (payload is! Map) return;
            final position = (payload['position'] as num?)?.toDouble() ?? 0;
            final duration = (payload['duration'] as num?)?.toDouble() ?? 0;
            final playing = payload['playing'] == true;
            final changed = playing != _webIsPlaying;
            _webVideoDetected = payload['ready'] == true;
            _webPosition = position;
            _webDuration = duration;
            _webIsPlaying = playing;
            if (changed && _isHost && !_applyingRemote) {
              _publish(playing ? 'playing' : 'paused');
            }
            if (mounted) setState(() {});
          } catch (_) {}
        });
        await controller.setNavigationDelegate(NavigationDelegate(
          onPageFinished: (_) async {
            if (!mounted) return;
            setState(() => _webReady = true);
            if (_isHost && data['status'] == 'playing') {
              await _webCommand('play');
            } else if (!_isHost) {
              await _applyRemoteState(data);
            }
            _syncTimer ??= Timer.periodic(const Duration(seconds: 2), (_) => _publishCurrentPosition());
          },
          onWebResourceError: (error) {
            if (mounted) setState(() => _error = 'تعذر تحميل مشغل Shaka: ${error.description}');
          },
        ));
        _web = controller;
        final source = jsonEncode(engineUrl);
        final html = '''<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1"><style>html,body{margin:0;background:#000;width:100%;height:100%;overflow:hidden}video{width:100%;height:100%;object-fit:contain}</style><script src="https://cdn.jsdelivr.net/npm/shaka-player@4.12.6/dist/shaka-player.compiled.js"></script></head><body><video id="video" controls playsinline></video><script>
          const video=document.getElementById('video');let player=null;
          window.__loveVerseSyncCommand=function(command,value){try{if(command==='play')video.play();else if(command==='pause')video.pause();else if(command==='seek')video.currentTime=Math.max(0,Number(value)||0);else if(command==='rate')video.playbackRate=Number(value)||1;}catch(e){}};
          function send(){try{LoveVerseSync.postMessage(JSON.stringify({ready:!!player,position:video.currentTime||0,duration:video.duration||0,playing:!video.paused&&!video.ended}));}catch(e){}}
          ['play','pause','seeked','timeupdate','ratechange','loadedmetadata'].forEach(e=>video.addEventListener(e,send));
          (async()=>{try{shaka.polyfill.installAll();if(!shaka.Player.isBrowserSupported())throw new Error('Browser غير مدعوم');player=new shaka.Player();await player.attach(video);await player.load($source);send();}catch(e){document.body.insertAdjacentHTML('beforeend','<div style="color:white;padding:8px">Shaka: '+String(e).replace(/[&<>]/g,'')+'</div>');}})();
          setInterval(send,1000);
        </script></body></html>''';
        await controller.loadHtmlString(html, baseUrl: 'https://loveverse.local/');
        if (mounted) setState(() => _error = null);
      } catch (error) {
        if (mounted) setState(() => _error = 'تعذر تهيئة Shaka Player: $error');
      }
      return;
    }
    if (data['sourceType'] == 'web' && playerMode != 'server' && resolvedStreamUrl.startsWith('http')) {
      // Prefer Flutter's native video surface when the page exposes a normal
      // HTTP(S) media URL. This avoids the common Android WebView black-frame
      // issue where audio plays but the embedded video surface stays black.
      try {
        final mediaUri=Uri.tryParse(resolvedStreamUrl);
        if(mediaUri!=null&&mediaUri.hasAuthority&&
          (mediaUri.scheme=='http'||mediaUri.scheme=='https')) {
          final referer=(data['streamReferer']??url).toString();
          final native=VideoPlayerController.networkUrl(mediaUri,
            httpHeaders:referer.isNotEmpty?{'Referer':referer}:const {});
          _video=native;
          await native.initialize().timeout(const Duration(seconds:35));
          await native.setLooping(false);
          final speed=(data['playbackSpeed'] as num?)?.toDouble()??1.0;
          await native.setPlaybackSpeed(speed);
          _playbackSpeed=speed;
          if(!mounted)return;
          setState(()=>_error=null);
          await _applyRemoteState(data);
          _syncTimer=Timer.periodic(const Duration(seconds:2),(_)=>_publishCurrentPosition());
          return;
        }
      } catch (_) {
        await _video?.dispose();
        _video=null;
        // The native engine could not access this URL (for example it needs
        // page cookies); fall through to the embedded WebView engine.
      }
    }
    if (data['sourceType'] == 'web') {
      try {
        final controller=WebViewController();
        await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await controller.addJavaScriptChannel('LoveVerseSync',onMessageReceived:(message){
          try{
            final payload=jsonDecode(message.message);
            if(payload is! Map)return;
            final detected=payload['ready']==true;
            final position=(payload['position'] as num?)?.toDouble()??0;
            final duration=(payload['duration'] as num?)?.toDouble()??0;
            final playing=payload['playing']==true;
            final changed=playing!=_webIsPlaying;
            final shouldRefresh=detected!=_webVideoDetected||changed||(_webPosition-position).abs()>1;
            _webVideoDetected=detected;_webIsPlaying=playing;_webPosition=position;_webDuration=duration;
            final extracted=(payload['src']??'').toString().trim();
            final parsed=Uri.tryParse(extracted);
            if(_isHost&&parsed!=null&&parsed.hasAuthority&&
              (parsed.scheme=='http'||parsed.scheme=='https')&&
              extracted!=_loadedResolvedUrl&&extracted!=_pendingResolvedStreamUrl){
              _pendingResolvedStreamUrl=extracted;
              _watchDb.collection('watchRooms').doc(widget.roomId).update({
                'resolvedStreamUrl':extracted,
                'streamReferer':(payload['page']??url).toString(),
              }).catchError((_) {});
            }
            if(shouldRefresh&&mounted)setState((){});
            if(changed&&_isHost&&!_applyingRemote)_publish(playing?'playing':'paused');
            if(playing && !_autoFullscreenOpened && mounted) {
              _autoFullscreenOpened=true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if(mounted && !_webFullscreenActive) _openFullscreen();
              });
            }
          }catch(_){}
        });
        await controller.setNavigationDelegate(NavigationDelegate(
          onPageFinished:(url)async{
            if(!mounted)return;
            setState(()=>_webReady=true);
            await _installWebVideoBridge();
            _syncTimer??=Timer.periodic(const Duration(seconds:2),(_)=>_publishCurrentPosition());
            if(mounted)await _applyRemoteState(data);
          },
          onWebResourceError:(error){
            // Embedded pages commonly fail optional ads/trackers. Only a main-frame
            // failure means the actual server page could not be displayed.
            if(error.isForMainFrame==true && mounted) {
              setState(()=>_error='تعذر تحميل صفحة السيرفر: ${error.description}');
            }
          },
        ));
        _web=controller;
        await controller.loadRequest(Uri.parse(url));
        if(mounted)setState(()=>_error=null);
      }catch(error){
        if(mounted)setState(()=>_error='تعذر فتح محوّل الموقع: $error');
      }
      return;
    }
    try {
      if (data['sourceType'] == 'youtube') {
        final id = data['videoId'] as String? ?? YoutubePlayerController.convertUrlToId(url);
        if (id == null) throw StateError('رابط يوتيوب غير صالح.');
        final controller = YoutubePlayerController.fromVideoId(
          videoId: id,
          autoPlay: false,
          onLoadError: (error) {
            if (mounted) {
              setState(() => _error = 'تعذر تحميل مشغل YouTube داخل التطبيق: $error');
            }
          },
          params: const YoutubePlayerParams(
            appId: 'com.futureyouth.forum',
            showControls: true,
            showFullscreenButton: true,
            strictRelatedVideos: true,
            interfaceLanguage: 'ar',
            captionLanguage: 'ar',
            enableCaption: true,
            playsInline: true,
          ),
        );
        _youtube = controller;
        _ytSub = controller.stream.listen((value) {
          if (value.hasError) {
            final code = value.error.code;
            if (mounted) {
              setState(() => _error = code == 101 || code == 150 || code == 152
                  ? 'يوتيوب رفض تشغيل هذا الفيديو داخل المشغل المضمّن (152/منع التضمين).'
                  : 'تعذر تشغيل فيديو YouTube داخل التطبيق. رمز الخطأ: $code');
            }
            return;
          }
          if (_applyingRemote) return;
          if (value.playerState == PlayerState.playing) {
            _publish('playing');
            if(!_autoFullscreenOpened && mounted) {
              _autoFullscreenOpened=true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if(mounted) _openFullscreen();
              });
            }
          }
          if (value.playerState == PlayerState.paused) _publish('paused');
        });
      } else {
        final controller = VideoPlayerController.networkUrl(Uri.parse(url));
        _video = controller;
        await controller.initialize();
        await controller.setLooping(false);
      }
      final initialSpeed = (data['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
      if (data['sourceType'] == 'youtube' && _youtube != null) {
        _youtube!.setPlaybackRate(initialSpeed);
      } else if (_video?.value.isInitialized == true) {
        await _video!.setPlaybackSpeed(initialSpeed);
      }
      _playbackSpeed = initialSpeed;
      if (!mounted) return;
      setState(() { _error = null; });
      _applyRemoteState(data);
      _syncTimer = Timer.periodic(const Duration(seconds: 4), (_) => _publishCurrentPosition());
    } catch (_) {
      if (mounted) setState(() => _error = data['sourceType'] == 'youtube' ? 'تعذر تضمين هذا المقطع. قد يكون خاصاً أو مقيّداً أو أن صاحبه منع التشغيل داخل التطبيقات.' : 'تعذر تشغيل رابط الفيديو المباشر. تأكد من صلاحية الرابط واتصال الإنترنت.');
    }
  }

  Future<void> _installWebVideoBridge() async {
    final controller=_web;if(controller==null)return;
    const script=r"""
(function(){
 try{
  if(window.__loveVerseSyncTimer)clearInterval(window.__loveVerseSyncTimer);
  const pick=function(){
   const docs=[document];
   Array.from(document.querySelectorAll('iframe')).forEach(frame=>{try{if(frame.contentDocument)docs.push(frame.contentDocument);}catch(e){}});
   let videos=docs.flatMap(doc=>Array.from(doc.querySelectorAll('video')));
   videos=videos.filter(v=>v.readyState>=1||v.currentSrc||v.src);
   videos.sort((a,b)=>(b.videoWidth*b.videoHeight)-(a.videoWidth*a.videoHeight));
   return videos[0]||null;
  };
  window.__loveVerseSyncCommand=function(command,value){
   const v=pick();if(!v)return false;
   try{
    if(command==='seek')v.currentTime=Math.max(0,Number(value)||0);
    else if(command==='play'){const p=v.play();if(p&&p.catch)p.catch(function(){});}
    else if(command==='pause')v.pause();
    else if(command==='rate')v.playbackRate=Number(value)||1;
    return true;
   }catch(e){return false;}
  };
  const send=function(){
   const v=pick();
   LoveVerseSync.postMessage(JSON.stringify({
    ready:!!v,position:v?(Number(v.currentTime)||0):0,
    duration:v&&Number.isFinite(v.duration)?v.duration:0,
    playing:!!v&&!v.paused&&!v.ended,
    src:v?(v.currentSrc||v.src||''):'',page:location.href
   }));
  };
  window.__loveVerseSyncTimer=setInterval(send,1000);send();
 }catch(e){}
})();
""";
    try{await controller.runJavaScript(script);}catch(_){}
  }

  Future<void> _webCommand(String command,[double value=0]) async {
    if(!_webReady||_web==null)return;
    try{await _web!.runJavaScript("window.__loveVerseSyncCommand&&window.__loveVerseSyncCommand('$command',${value.toString()});");}catch(_){}
  }

  double _targetPosition(Map<String, dynamic> data) {
    var position = (data['positionSeconds'] as num?)?.toDouble() ?? 0;
    if (data['status'] == 'playing' && data['updatedAt'] is Timestamp) {
      position += DateTime.now().difference((data['updatedAt'] as Timestamp).toDate()).inMilliseconds / 1000;
    }
    return position.clamp(0, 864000).toDouble();
  }

  Future<void> _applyRemoteState(Map<String, dynamic> data) async {
    if (data['controlUid'] == _uid || _loadedUrl != data['url']) return;
    _applyingRemote = true;
    try {
      final target = _targetPosition(data);
      if (_isShaka && _webReady) {
        if ((_webPosition - target).abs() > 1.0) await _webCommand('seek', target);
        if (data['status'] == 'playing' && !_webIsPlaying) await _webCommand('play');
        if (data['status'] != 'playing' && _webIsPlaying) await _webCommand('pause');
      } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
        final current = _ijkPlayer!.currentPos;
        final desired = Duration(milliseconds: (target * 1000).round());
        if ((current - desired).inMilliseconds.abs() > 1000) {
          await _ijkPlayer!.seekTo(desired.inMilliseconds);
        }
        if (data['status'] == 'playing' && !_ijkPlayer!.state.isPlaying) {
          await _ijkPlayer!.start();
        } else if (data['status'] != 'playing' && _ijkPlayer!.state.isPlaying) {
          await _ijkPlayer!.pause();
        }
      } else if (_mediaKitPlayer != null) {
        final current = _mediaKitPlayer!.state.position;
        final desired = Duration(milliseconds: (target * 1000).round());
        if ((current - desired).inMilliseconds.abs() > 1000) {
          await _mediaKitPlayer!.seek(desired);
        }
        if (data['status'] == 'playing' && !_mediaKitPlayer!.state.playing) {
          await _mediaKitPlayer!.play();
        } else if (data['status'] != 'playing' && _mediaKitPlayer!.state.playing) {
          await _mediaKitPlayer!.pause();
        }
      } else if (data['sourceType'] == 'youtube' && _youtube != null) {
        final current = _youtube!.currentTime;
        if ((current - target).abs() > 1.0) _youtube!.seekTo(seconds: target, allowSeekAhead: true);
        if (data['status'] == 'playing') {
          if (_youtube!.value.playerState != PlayerState.playing) _youtube!.playVideo();
        } else {
          if (_youtube!.value.playerState == PlayerState.playing) _youtube!.pauseVideo();
        }
      } else if(data['sourceType']=='web'&&_webReady){
        if((_webPosition-target).abs()>1.0)await _webCommand('seek',target);
        if(data['status']=='playing'&&!_webIsPlaying)await _webCommand('play');
        if(data['status']!='playing'&&_webIsPlaying)await _webCommand('pause');
      } else if (_video?.value.isInitialized == true) {
        final current = _video!.value.position.inMilliseconds / 1000;
        if ((current - target).abs() > 1.0) await _video!.seekTo(Duration(milliseconds: (target * 1000).round()));
        if (data['status'] == 'playing' && !_video!.value.isPlaying) await _video!.play();
        if (data['status'] != 'playing' && _video!.value.isPlaying) await _video!.pause();
      }
      final remoteSpeed = (data['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
      if ((remoteSpeed - _playbackSpeed).abs() > 0.01) {
        if (_isShaka && _webReady) {
          await _webCommand('rate', remoteSpeed);
        } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
          await _ijkPlayer!.setSpeed(remoteSpeed);
        } else if (_mediaKitPlayer != null) {
          await _mediaKitPlayer!.setRate(remoteSpeed);
        } else if (data['sourceType'] == 'youtube' && _youtube != null) {
          _youtube!.setPlaybackRate(remoteSpeed);
        } else if(data['sourceType']=='web'&&_webReady){
          await _webCommand('rate',remoteSpeed);
        } else if (_video?.value.isInitialized == true) {
          await _video!.setPlaybackSpeed(remoteSpeed);
        }
        _playbackSpeed = remoteSpeed;
        if (mounted) setState(() {});
      }
    } catch (_) {
      // A temporary buffering/network error should not break the room listener.
    } finally {
      _applyingRemote = false;
    }
  }

  Future<double> _currentPosition() async {
    if (_isYoutube && _youtube != null) return _youtube!.currentTime;
    if (_isShaka && _webReady) return _webPosition;
    if (_ijkPlayer != null) return _ijkPlayer!.currentPos.inMilliseconds / 1000;
    if (_mediaKitPlayer != null) return _mediaKitPlayer!.state.position.inMilliseconds / 1000;
    if(_room['sourceType']=='web'&&_webReady)return _webPosition;
    if (_video?.value.isInitialized == true) return _video!.value.position.inMilliseconds / 1000;
    return (_room['positionSeconds'] as num?)?.toDouble() ?? 0;
  }

  Future<void> _publish(String status) async {
    if (_applyingRemote || _busy) return;
    _busy = true;
    try {
      final position = await _currentPosition();
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'status': status,
        'positionSeconds': position,
        'playbackSpeed': _playbackSpeed,
        'updatedAt': FieldValue.serverTimestamp(),
        'controlUid': _uid,
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر مزامنة حالة المشاهدة.');
    } finally { _busy = false; }
  }

  Future<void> _publishCurrentPosition() async {
    if (!_isHost || _room['status'] != 'playing' || _busy) return;
    _busy = true;
    try {
      final position = await _currentPosition();
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'positionSeconds': position,
        'playbackSpeed': _playbackSpeed,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {} finally { _busy = false; }
  }

  // Embedded players on Android/WebView may block remote autoplay until the
  // viewer performs one local gesture. Unlock once, then remote room sync works.
  Future<void> _enableViewerPlayback() async {
    try {
      if (_isShaka && _webReady) {
        await _webCommand('play');
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await _webCommand('pause');
      } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
        await _ijkPlayer!.start();
        await _ijkPlayer!.pause();
      } else if (_mediaKitPlayer != null) {
        await _mediaKitPlayer!.play();
        await _mediaKitPlayer!.pause();
      } else if (_isYoutube && _youtube != null) {
        _youtube!.playVideo();
        _youtube!.pauseVideo();
      } else if(_room['sourceType']=='web'&&_webReady){
        await _webCommand('play');await Future<void>.delayed(const Duration(milliseconds:250));await _webCommand('pause');
      } else if (_video?.value.isInitialized == true) {
        await _video!.play();
        await _video!.pause();
      }
      if (!mounted) return;
      setState(() => _viewerPlaybackUnlocked = true);
      await _applyRemoteState(_room);
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تفعيل تشغيل الفيديو على جهازك. جرّب فتح المقطع في YouTube.');
    }
  }

  Future<void> _togglePlayback() async {
    if (_isShaka && _webReady) {
      if (_webIsPlaying) {
        await _webCommand('pause');
        await _publish('paused');
      } else {
        await _webCommand('play');
        await _publish('playing');
      }
    } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
      if (_ijkPlayer!.state.isPlaying) {
        await _ijkPlayer!.pause();
        await _publish('paused');
      } else {
        await _ijkPlayer!.start();
        await _publish('playing');
      }
    } else if (_mediaKitPlayer != null) {
      if (_mediaKitPlayer!.state.playing) {
        await _mediaKitPlayer!.pause();
        await _publish('paused');
      } else {
        await _mediaKitPlayer!.play();
        await _publish('playing');
      }
    } else if (_isYoutube && _youtube != null) {
      if (_youtube!.value.playerState == PlayerState.playing) {
        _youtube!.pauseVideo();
        await _publish('paused');
      } else {
        _youtube!.playVideo();
        await _publish('playing');
      }
    } else if(_room['sourceType']=='web'&&_webReady&&_webVideoDetected){
      if(_webIsPlaying){await _webCommand('pause');await _publish('paused');}
      else{await _webCommand('play');await _publish('playing');}
    } else if (_video?.value.isInitialized == true) {
      if (_video!.value.isPlaying) {
        await _video!.pause();
        await _publish('paused');
      } else {
        await _video!.play();
        await _publish('playing');
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _seekBy(int seconds) async {
    final current = await _currentPosition();
    final next = (current + seconds).clamp(0, 864000).toDouble();
    if (_isShaka && _webReady) {
      await _webCommand('seek', next);
    } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
      await _ijkPlayer!.seekTo((next * 1000).round());
    } else if (_mediaKitPlayer != null) {
      await _mediaKitPlayer!.seek(Duration(milliseconds: (next * 1000).round()));
    } else if (_isYoutube && _youtube != null) {
      _youtube!.seekTo(seconds: next, allowSeekAhead: true);
    } else if(_room['sourceType']=='web'&&_webReady){await _webCommand('seek',next);}
    else if (_video?.value.isInitialized == true) {
      await _video!.seekTo(Duration(seconds: next.round()));
    }
    await _publish(_room['status'] == 'playing' ? 'playing' : 'paused');
  }




  bool _isDirectVideoUrl(Uri uri) {
    final p = uri.path.toLowerCase();
    return p.endsWith('.mp4') || p.endsWith('.m3u8') || p.endsWith('.m4v') || p.endsWith('.mov') || p.endsWith('.webm');
  }
  void _showEngineNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _changePlayerEngine(String engine) async {
    if (!_isHost) return;
    if (_isYoutube && engine != 'media3') {
      _showEngineNotice('YouTube يستخدم مشغله المخصص؛ بقية المحركات لا تتحكم بمشغل YouTube المضمّن.');
      return;
    }
    if (engine == 'shaka' &&
        !RegExp(r'\.(m3u8|mpd)(?:$|\?)', caseSensitive: false)
            .hasMatch((_room['resolvedStreamUrl'] ?? _room['url'] ?? '').toString())) {
      _showEngineNotice('Shaka يحتاج رابط HLS m3u8 أو DASH mpd مباشر.');
      return;
    }
    try {
      final position = await _currentPosition();
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'playerEngine': engine,
        'status': 'paused',
        'positionSeconds': position,
        'updatedAt': FieldValue.serverTimestamp(),
        'controlUid': _uid,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(engine == 'mpv'
              ? 'تم اختيار MPV لجميع أعضاء الغرفة.'
              : engine == 'ijk'
                  ? 'تم اختيار IJKPlayer لجميع أعضاء الغرفة.'
                  : engine == 'shaka'
                      ? 'تم اختيار Shaka Player لجميع أعضاء الغرفة.'
                      : 'تم اختيار Media3 / ExoPlayer لجميع أعضاء الغرفة.'),
        ));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تغيير محرك التشغيل للغرفة.');
    }
  }

  Future<void> _changeRoomUrl() async {
    if (!_isHost) return;
    final input = TextEditingController(text: _room['url'] as String? ?? '');
    String? error;
    final raw = await showDialog<String>(context: context, builder: (c) => StatefulBuilder(builder: (c, refresh) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(title: const Text('تغيير الحلقة أو رابط المشاهدة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('ألصق رابط الحلقة الجديدة أو رابط موقع للمشاهدة.'),
          const SizedBox(height: 10),
          TextField(controller: input, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: 'https://', border: OutlineInputBorder())),
          if (error != null) Text(error!, style: const TextStyle(color: Colors.red)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final u = Uri.tryParse(input.text.trim());
            if (u == null || !u.hasScheme || !['http','https'].contains(u.scheme)) { refresh(() => error = 'الرابط غير صحيح.'); return; }
            Navigator.pop(c, input.text.trim());
          }, child: const Text('تحديث للجميع')),
        ],
      ),
    )));
    input.dispose();
    if (raw == null) return;
    final uri = Uri.parse(raw);
    final id = YoutubePlayerController.convertUrlToId(raw);
    final type = id != null ? 'youtube' : (_isDirectVideoUrl(uri)||UniversalMediaLink.classify(raw)==MediaLinkKind.direct) ? 'direct' : 'web';
    try {
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'url': raw, 'masterUrl': raw, 'selectedQuality': 'تلقائي', 'sourceType': type, 'videoId': id,
        'status': 'paused', 'positionSeconds': 0, 'playerMode': 'auto',
        'updatedAt': FieldValue.serverTimestamp(), 'controlUid': _uid,
      });
      if (mounted) setState(() => _error = null);
    } catch (_) { if (mounted) setState(() => _error = 'تعذر تغيير الرابط. تأكد من تحديث قواعد Firestore.'); }
  }
  Future<void> _openRoomWebsite() async {
    final uri = Uri.tryParse(_room['url'] as String? ?? '');
    if (uri != null && uri.hasScheme) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openRoomWebsiteInside() async {
    final raw=(_room['url']??'').toString().trim();
    final uri=Uri.tryParse(raw);
    if(uri==null||!uri.hasAuthority||!['http','https'].contains(uri.scheme))return;
    try{
      _syncTimer?.cancel();
      await _video?.dispose();
      _video=null;
      _youtube?.close();
      _youtube=null;
      final controller=WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF080808))
        ..setNavigationDelegate(NavigationDelegate(
          onPageStarted:(_){if(mounted)setState(()=>_error=null);},
          onWebResourceError:(e){
            if(mounted)setState(()=>_error='تعذر فتح صفحة السيرفر: ${e.description}');
          },
        ));
      _web=controller;
      _webReady=false;
      if(mounted)setState((){
        _room={..._room,'sourceType':'web'};
        _error=null;
      });
      await controller.loadRequest(uri);
    }catch(e){
      if(mounted)setState(()=>_error='تعذر فتح صفحة السيرفر داخل التطبيق: $e');
    }
  }
  Future<List<Map<String, String>>> _discoverHlsQualities(String rawUrl) async {
    try {
      final uri = Uri.parse(rawUrl);
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return <Map<String, String>>[];
      final lines = const LineSplitter().convert(response.body);
      final result = <Map<String, String>>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
        var next = i + 1;
        while (next < lines.length && (lines[next].trim().isEmpty || lines[next].trim().startsWith('#'))) { next++; }
        if (next >= lines.length) continue;
        final resolution = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(line)?.group(1);
        final bandwidth = RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false).firstMatch(line)?.group(1);
        final height = resolution == null ? null : int.tryParse(resolution);
        final label = height != null ? '${height}p' : bandwidth != null ? '${(int.parse(bandwidth) / 1000000).toStringAsFixed(1)} Mbps' : 'جودة متاحة';
        result.add(<String, String>{'label': label, 'url': uri.resolve(lines[next].trim()).toString()});
      }
      final unique=<String,Map<String,String>>{};
      for(final option in result){unique.putIfAbsent(option['url']!,()=>option);}
      final cleaned=unique.values.toList();
      cleaned.sort((a, b) => (int.tryParse(b['label']!.replaceAll('p', '')) ?? 0).compareTo(int.tryParse(a['label']!.replaceAll('p', '')) ?? 0));
      return cleaned;
    } catch (_) {
      return <Map<String, String>>[];
    }
  }

  Future<void> _selectQuality(Map<String, String> quality) async {
    if (!_isHost) {
      if (mounted) setState(() => _error = 'اختيار الجودة متاح لمضيف الغرفة حتى تبقى الجودة موحدة للجميع.');
      return;
    }
    final master = (_room['masterUrl'] ?? _room['url'] ?? '').toString();
    if (quality['url'] == null || master.isEmpty) return;
    try {
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'masterUrl': master,
        'url': quality['url'],
        'selectedQuality': quality['label'] ?? 'تلقائي',
        'status': 'paused',
        'positionSeconds': await _currentPosition(),
        'updatedAt': FieldValue.serverTimestamp(),
        'controlUid': _uid,
      });
      if (mounted) setState(() => _selectedQuality = quality['label'] ?? 'تلقائي');
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تغيير الجودة لجميع أعضاء الغرفة.');
    }
  }

  Future<void> _seekToPosition(Duration position) async {
    final duration = _isShaka
        ? Duration(milliseconds: (_webDuration * 1000).round())
        : _ijkPlayer?.value.duration ??
            _mediaKitPlayer?.state.duration ??
            _video?.value.duration ?? Duration.zero;
    final nonNegative = position < Duration.zero ? Duration.zero : position;
    final target = duration > Duration.zero && nonNegative > duration
        ? duration : nonNegative;
    if (_isShaka && _webReady) {
      await _webCommand('seek', target.inMilliseconds / 1000);
    } else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) {
      await _ijkPlayer!.seekTo(target.inMilliseconds);
    } else if (_mediaKitPlayer != null) {
      await _mediaKitPlayer!.seek(target);
    } else if (_video?.value.isInitialized == true) {
      await _video!.seekTo(target);
    }
    await _publish(_room['status'] == 'playing' ? 'playing' : 'paused');
  }

  String _formatTime(Duration value) {
    final seconds = value.inSeconds;
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final sec = seconds % 60;
    return h > 0 ? '${h}:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}' : '${m}:${sec.toString().padLeft(2, '0')}';
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    try {
      if (_isShaka && _webReady) { await _webCommand('rate', speed); }
      else if (_ijkPlayer != null && _ijkPlayer!.state.isPlayable) { await _ijkPlayer!.setSpeed(speed); }
      else if (_mediaKitPlayer != null) { await _mediaKitPlayer!.setRate(speed); }
      else if (_isYoutube && _youtube != null) { _youtube!.setPlaybackRate(speed); }
      else if(_room['sourceType']=='web'&&_webReady){await _webCommand('rate',speed);}
      else if (_video?.value.isInitialized == true) { await _video!.setPlaybackSpeed(speed); }
      if (mounted) setState(() => _playbackSpeed = speed);
      await _watchDb.collection('watchRooms').doc(widget.roomId).update({
        'playbackSpeed': speed,
        'updatedAt': FieldValue.serverTimestamp(),
        'controlUid': _uid,
      });
    } catch (_) { if (mounted) setState(() => _error = 'مصدر الفيديو لا يدعم تغيير السرعة أو تعذرت مزامنته.'); }
  }
  Future<void> _openFullscreen() async {
    final isWeb = (_room['sourceType']=='web' || _isShaka) && _web!=null;
    if(isWeb) {
      try {
        await _web!.runJavaScript(r"""
          (function(){
            try {
              if(!document.getElementById('__loveverse_hide_comments')){
                const style=document.createElement('style');
                style.id='__loveverse_hide_comments';
                style.textContent='#comments,ytd-comments,#secondary,#related,ytd-watch-next-secondary-results-renderer,.ytp-endscreen-content{display:none!important}html,body{background:#000!important}';
                document.head.appendChild(style);
              }
            }catch(e){}
          })();
        """);
      } catch (_) {}
      if(mounted)setState(()=>_webFullscreenActive=true);
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _WatchPartyFullscreenPage(
      youtube: _youtube, video: _video, web: isWeb ? _web : null,
      mediaKitVideo: _mediaKitVideo, mediaKitPlayer: _mediaKitPlayer, ijkPlayer: _ijkPlayer,
      isYoutube: _isYoutube, isWeb: isWeb,
      onSeek: _seekBy, onSeekTo: _seekToPosition, onToggle: _togglePlayback, onSpeed: _setPlaybackSpeed, speed: _playbackSpeed,
      qualities: _qualityOptions, selectedQuality: _selectedQuality, onQuality: _selectQuality,
    )));
    if(isWeb && mounted)setState(()=>_webFullscreenActive=false);
  }

  Future<bool> _roomChatIsMuted() async {
    final mute = await _watchDb.collection('watchRooms').doc(widget.roomId).collection('roomMutes').doc(_uid).get();
    final d = mute.data() ?? {};
    if (d['permanent'] == true) return true;
    final until = d['until'];
    return until is Timestamp && until.toDate().isAfter(DateTime.now());
  }

  Future<void> _sendRoomMedia(String type, String url, {int? durationSeconds}) async {
    if (await _roomChatIsMuted()) { if (mounted) setState(() => _error = 'أنت مكتوم من دردشة هذه الغرفة فقط.'); return; }
    final p = await _watchDb.collection('publicProfiles').doc(_uid).get();
    final name = (p.data()?['name'] as String?) ?? FirebaseAuth.instance.currentUser?.displayName ?? 'عضو';
    await _watchDb.collection('watchRooms').doc(widget.roomId).collection('messages').add({
      'senderUid': _uid, 'senderName': name, 'text': type == 'image' ? 'صورة' : 'رسالة صوتية',
      'type': type, 'mediaUrl': url, if (durationSeconds != null) 'durationSeconds': durationSeconds,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _sendRoomImage() async {
    if (_sendingChat) return;
    try {
      if (await _roomChatIsMuted()) { if (mounted) setState(() => _error = 'أنت مكتوم من دردشة هذه الغرفة فقط.'); return; }
      final file = await _roomPicker.pickImage(source: ImageSource.gallery);
      if (file == null) return;
      if (mounted) setState(() { _sendingChat = true; _error = null; });
      final url = await uploadForumMedia(file, folder: 'watch-rooms', roomId: widget.roomId);
      await _sendRoomMedia('image', url);
    } catch (e) { if (mounted) setState(() => _error = 'تعذر إرسال الصورة: $e'); }
    finally { if (mounted) setState(() => _sendingChat = false); }
  }

  Future<void> _toggleRoomVoice() async {
    if (_sendingChat) return;
    if (!_recordingRoomVoice) {
      try {
        if (await _roomChatIsMuted()) { if (mounted) setState(() => _error = 'أنت مكتوم من دردشة هذه الغرفة فقط.'); return; }
        if (!await _roomRecorder.hasPermission()) { if (mounted) setState(() => _error = 'اسمح للتطبيق باستخدام المايك لتسجيل الفويس.'); return; }
        final dir = await Directory.systemTemp.createTemp('watch_room_voice_');
        final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _roomRecorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100), path: path);
        if (mounted) setState(() { _recordingRoomVoice = true; _roomVoiceStarted = DateTime.now(); _roomVoicePath = path; _error = null; });
      } catch (e) { if (mounted) setState(() => _error = 'تعذر بدء تسجيل الفويس: $e'); }
      return;
    }
    try {
      final path = await _roomRecorder.stop();
      final started = _roomVoiceStarted;
      if (mounted) setState(() { _recordingRoomVoice = false; _roomVoiceStarted = null; });
      final fp = path ?? _roomVoicePath;
      if (fp == null || started == null) return;
      final seconds = DateTime.now().difference(started).inSeconds;
      if (seconds < 1 || seconds > 180) { if (mounted) setState(() => _error = 'مدة الفويس لازم تكون بين ثانية و3 دقائق.'); return; }
      final file = File(fp);
      if (!await file.exists() || await file.length() == 0) return;
      if (mounted) setState(() => _sendingChat = true);
      final url = await uploadForumMedia(XFile(fp, name: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a'), folder: 'watch-rooms', roomId: widget.roomId);
      await _sendRoomMedia('voice', url, durationSeconds: seconds);
      try { await file.delete(); } catch (_) {}
    } catch (e) { if (mounted) setState(() => _error = 'تعذر إرسال الفويس: $e'); }
    finally { if (mounted) setState(() { _sendingChat = false; _recordingRoomVoice = false; }); }
  }

  Future<void> _manageRoomMembers() async {
    if (!_isHost && FirebaseAuth.instance.currentUser?.email?.toLowerCase() != 'husinalzerjaoe@gmail.com') return;
    final people = await _watchDb.collection('watchRooms').doc(widget.roomId).collection('participants').get();
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (c) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: const Text('إدارة أعضاء الغرفة'),
      content: SizedBox(width: 360, child: ListView(shrinkWrap: true, children: people.docs.where((p) => p.id != _uid).map((p) => ListTile(
        title: Text((p.data()['name'] ?? 'عضو').toString()), subtitle: const Text('كتم دردشة الغرفة فقط'),
        trailing: PopupMenuButton<int>(onSelected: (mins) async {
          final ref = _watchDb.collection('watchRooms').doc(widget.roomId).collection('roomMutes').doc(p.id);
          if (mins == -1) { await ref.delete(); }
          else { await ref.set({'uid': p.id, 'by': _uid, 'permanent': mins == 0, 'until': mins == 0 ? null : Timestamp.fromDate(DateTime.now().add(Duration(minutes: mins))), 'updatedAt': FieldValue.serverTimestamp()}); }
          if (mounted) setState(() => _error = mins == -1 ? 'تم إلغاء الكتم.' : 'تم تطبيق الكتم داخل هذه الغرفة.');
        }, itemBuilder: (_) => const [PopupMenuItem(value: 10, child: Text('10 دقائق')), PopupMenuItem(value: 60, child: Text('ساعة')), PopupMenuItem(value: 1440, child: Text('24 ساعة')), PopupMenuItem(value: 0, child: Text('دائم')), PopupMenuItem(value: -1, child: Text('إلغاء الكتم'))]),
      )).toList())),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))],
    )));
  }

  Future<void> _deleteRoom() async {
    if (!_isHost && FirebaseAuth.instance.currentUser?.email?.toLowerCase() != 'husinalzerjaoe@gmail.com') return;
    final yes = await showDialog<bool>(context: context, builder: (c) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: const Text('حذف غرفة المشاهدة؟'), content: const Text('ستختفي الغرفة من القائمة ولن يستطيع الأعضاء الدخول إليها.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف'))],
    )));
    if (yes != true) return;
    await _watchDb.collection('watchRooms').doc(widget.roomId).update({'active': false, 'status': 'paused'});
    if (mounted) Navigator.pop(context);
  }

  Future<void> _toggleMessageReaction(String messageId, String? current, String emoji) async {
    if (await _roomChatIsMuted()) {
      if (mounted) setState(() => _error = 'أنت مكتوم من دردشة هذه الغرفة فقط.');
      return;
    }
    try {
      await _watchDb.collection('watchRooms').doc(widget.roomId)
          .collection('messages').doc(messageId).update({
        'reactions.$_uid': current == emoji ? FieldValue.delete() : emoji,
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إرسال التفاعل. تحقق من قواعد Firestore المحدّثة.');
    }
  }

  Future<void> _sendRoomMessage() async {
    final text = _chatText.text.trim();
    if (text.isEmpty || _sendingChat) return;
    if (await _roomChatIsMuted()) { if (mounted) setState(() => _error = 'أنت مكتوم من دردشة هذه الغرفة فقط.'); return; }
    setState(() => _sendingChat = true);
    try {
      final profile = await _watchDb.collection('publicProfiles').doc(_uid).get();
      final name = (profile.data()?['name'] as String?) ??
          FirebaseAuth.instance.currentUser?.displayName ?? 'عضو';
      await _watchDb.collection('watchRooms').doc(widget.roomId)
          .collection('messages').add({
        'senderUid': _uid,
        'senderName': name,
        'type': 'text',
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _chatText.clear();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إرسال رسالة الغرفة. تأكد من نشر قواعد Firestore المحدّثة.');
    } finally {
      if (mounted) setState(() => _sendingChat = false);
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _playerControlsTimer?.cancel();
    _mediaKitErrorSub?.cancel();
    _mediaKitPlayer?.dispose();
    _ijkPlayer?.release();
    _web=null;
    WidgetsBinding.instance.removeObserver(this);
    _roomSub?.cancel();
    _chatText.dispose();
    _roomRecorder.dispose();
    _roomVoicePlayer.dispose();
    _watchDb.collection('watchRooms').doc(widget.roomId).collection('participants').doc(_uid).delete().catchError((_) {});
    _ytSub?.cancel();
    _youtube?.close();
    _video?.dispose();
    super.dispose();
  }

  void _revealPlayerControls() {
    _playerControlsTimer?.cancel();
    if (mounted) setState(() => _showPlayerControls = true);
    _playerControlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _showPlayerControls = false);
    });
  }

  void _togglePlayerControls() {
    if (_showPlayerControls) {
      _playerControlsTimer?.cancel();
      setState(() => _showPlayerControls = false);
    } else {
      _revealPlayerControls();
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: Text(_room['name'] as String? ?? 'غرفة مشاهدة'), actions: [if (_isHost) PopupMenuButton<String>(tooltip: 'محرك التشغيل المتزامن', icon: const Icon(Icons.video_settings), onSelected: _changePlayerEngine, itemBuilder: (_) => const [PopupMenuItem(value: 'media3', child: Text('Media3 / ExoPlayer (الافتراضي)')), PopupMenuItem(value: 'mpv', child: Text('MPV / MediaKit')), PopupMenuItem(value: 'ijk', child: Text('IJKPlayer')), PopupMenuItem(value: 'shaka', child: Text('Shaka Player (HLS/DASH)'))]), IconButton(tooltip: 'مكالمة صوتية مباشرة مع الموجودين بالغرفة', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NativeWebRtcAudioRoomPage(roomId: widget.roomId, collectionName: 'watchRooms'))), icon: const Icon(Icons.headset_mic_rounded)), if (_isHost) IconButton(tooltip: 'تغيير رابط الحلقة', onPressed: _changeRoomUrl, icon: const Icon(Icons.link)), if (_isHost || FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com') PopupMenuButton<String>(onSelected: (v) { if (v == 'members') _manageRoomMembers(); if (v == 'delete') _deleteRoom(); }, itemBuilder: (_) => const [PopupMenuItem(value: 'members', child: Text('إدارة الأعضاء والكتم')), PopupMenuItem(value: 'delete', child: Text('حذف الغرفة'))])]),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFF101326), Color(0xFF211A3C), Color(0xFF101923)],
          ),
        ),
        child: ListView(padding: const EdgeInsets.all(12), children: [
        if (_error != null) Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_error!),
              Wrap(spacing:8,runSpacing:6,children:[
                OutlinedButton.icon(onPressed:_recoverRoomConnection,icon:const Icon(Icons.refresh),label:const Text('إعادة المحاولة')),
                OutlinedButton.icon(onPressed:_openRoomWebsiteInside,icon:const Icon(Icons.web),label:const Text('جرّب فتحه داخل صفحة السيرفر')),
                OutlinedButton.icon(onPressed:_openRoomWebsite,icon:const Icon(Icons.open_in_new),label:Text(_isYoutube?'فتح في تطبيق YouTube':'فتح في متصفح خارجي')),
              ]),
            ],
          )),
        ),
        if ((_room['sourceType'] == 'web' || _isShaka) && _web != null) Card(child: Padding(padding: const EdgeInsets.all(10), child: Row(children:[Icon(_webVideoDetected?Icons.sync:Icons.public,color:_webVideoDetected?Colors.greenAccent:Colors.orangeAccent),const SizedBox(width:8),Expanded(child:Text(_webVideoDetected?'تم العثور على مشغّل فيديو HTML5 — المزامنة مفعّلة.':'نبحث عن مشغّل HTML5 داخل الموقع. إذا كان الفيديو داخل iframe محمي فقد لا يمكن التحكم به.'))]))),
        if (_room['sourceType'] != 'web' || _web != null)
          LayoutBuilder(builder: (context, constraints) {
            final playerHeight = (MediaQuery.of(context).size.width * .68)
                .clamp(300.0, MediaQuery.of(context).size.height * .52).toDouble();
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _togglePlayerControls,
              child: SizedBox(
                width: double.infinity,
                height: playerHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(fit: StackFit.expand, children: [
                    Container(color: Colors.black,
                      child: (_room['sourceType']=='web' || _isShaka) && _web!=null
                        ? (_webFullscreenActive
                            ? const Center(child:CircularProgressIndicator())
                            : WebViewWidget(controller:_web!))
                        : _youtube != null
                        ? Center(child: YoutubePlayer(controller: _youtube!, aspectRatio: 16 / 9))
                        : _mediaKitVideo != null
                          ? Video(controller: _mediaKitVideo!)
                        : _ijkPlayer != null
                          ? FlutterIjkView(player: _ijkPlayer!, color: Colors.black)
                        : _video?.value.isInitialized == true
                          ? FittedBox(fit: BoxFit.contain, child: SizedBox(
                              width: playerHeight * _video!.value.aspectRatio,
                              height: playerHeight,
                              child: VideoPlayer(_video!),
                            ))
                          : const Center(child: CircularProgressIndicator()),
                    ),
                    if (_showPlayerControls)
                      Positioned.fill(child: DecoratedBox(
                        decoration: const BoxDecoration(gradient: LinearGradient(
                          begin: Alignment.topCenter, end: Alignment.bottomCenter,
                          colors: [Colors.black54, Colors.transparent, Colors.black87],
                          stops: [0, .45, 1],
                        )),
                        child: Stack(children: [
                          Positioned(top: 6, left: 6, child: IconButton.filledTonal(
                            onPressed: _openFullscreen,
                            tooltip: 'ملء الشاشة',
                            icon: const Icon(Icons.fullscreen, size: 27),
                          )),
                          if (_room['sourceType']=='web'&&_webVideoDetected)
                            Positioned(left:12,right:12,bottom:8,child:Column(mainAxisSize:MainAxisSize.min,children:[
                              Slider(value:_webDuration>0?_webPosition.clamp(0,_webDuration).toDouble():0,min:0,max:_webDuration>0?_webDuration:1,onChanged:_webDuration>0?(v)=>_webCommand('seek',v):null,onChangeEnd:(v)=>_publish(_room['status']=='playing'?'playing':'paused')),
                              IconButton.filledTonal(onPressed:_togglePlayback,icon:Icon(_webIsPlaying?Icons.pause_rounded:Icons.play_arrow_rounded)),
                            ])),
                          if (_video?.value.isInitialized == true)
                            Positioned(left: 12, right: 12, bottom: 8,
                              child: ValueListenableBuilder<VideoPlayerValue>(
                                valueListenable: _video!,
                                builder: (context, value, _) {
                                  final duration = value.duration;
                                  final position = value.position > duration ? duration : value.position;
                                  final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
                                  return Column(mainAxisSize: MainAxisSize.min, children: [
                                    Row(children: [
                                      Text(_formatTime(position), style: const TextStyle(color: Colors.white, fontSize: 12, shadows: [Shadow(blurRadius: 4, color: Colors.black)])),
                                      const Spacer(),
                                      Text('-${_formatTime(duration - position)}', style: const TextStyle(color: Colors.white, fontSize: 12, shadows: [Shadow(blurRadius: 4, color: Colors.black)])),
                                    ]),
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 4,
                                        activeTrackColor: _watchBrand,
                                        inactiveTrackColor: Colors.white54,
                                        thumbColor: Colors.white,
                                        overlayColor: _watchBrand.withValues(alpha: .22),
                                      ),
                                      child: Slider(
                                        min: 0,
                                        max: maxMs.toDouble(),
                                        value: position.inMilliseconds.clamp(0, maxMs).toDouble(),
                                        onChanged: (v) => _video!.seekTo(Duration(milliseconds: v.round())),
                                        onChangeEnd: (v) => _publish(_room['status'] == 'playing' ? 'playing' : 'paused'),
                                      ),
                                    ),
                                    IconButton.filledTonal(
                                      onPressed: _togglePlayback,
                                      iconSize: 30,
                                      icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                                    ),
                                  ]);
                                },
                              ),
                            ),
                        ]),
                      )),
                    if (!_isHost && !_viewerPlaybackUnlocked && (_youtube != null || _video?.value.isInitialized == true || (_room['sourceType']=='web'&&_webReady&&_webVideoDetected)))
                      Positioned.fill(child: Material(
                        color: Colors.black54,
                        child: Center(child: FilledButton.icon(
                          onPressed: _enableViewerPlayback,
                          icon: const Icon(Icons.touch_app_rounded),
                          label: const Text('اضغط لتفعيل المشاهدة المتزامنة'),
                        )),
                      )),
                  ]),
                ),
              ),
            );
          }),
        const SizedBox(height: 12),
        if (_room['sourceType'] == 'web' || _isShaka) Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: _isHost ? _changeRoomUrl : null, icon: const Icon(Icons.link), label: const Text('تغيير رابط الموقع'))),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _watchDb.collection('watchRooms').doc(widget.roomId).collection('participants').snapshots(),
          builder: (context, snapshot) {
            final people = snapshot.data?.docs ?? [];
            return Card(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
              const Icon(Icons.groups_rounded, color: _watchBrand),
              const SizedBox(width: 8),
              Text('المشاهدون (' + people.length.toString() + ')', style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 10),
              Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: people.map((person) {
                final d = person.data();
                final photo = d['photoUrl'] as String? ?? '';
                final name = d['name'] as String? ?? 'عضو';
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 9),
                  child: Tooltip(
                    message: name,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      CircleAvatar(
                        radius: 19,
                        backgroundColor: _watchBrand.withValues(alpha: .12),
                        backgroundImage: photo.startsWith('https://') ? NetworkImage(photo) : null,
                        child: photo.startsWith('https://') ? null : Text(name.isEmpty ? '؟' : name.characters.first),
                      ),
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 88),
                        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ),
                );
              }).toList()))),
            ])));
          },
        ),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          Row(children: [
            Icon(_room['status'] == 'playing' ? Icons.play_circle : Icons.pause_circle, color: _watchBrand),
            const SizedBox(width: 8),
            Expanded(child: Text(_isHost ? 'أنت مضيف الغرفة — تحكم بالتشغيل للجميع' : 'مشاهدة متزامنة مع المضيف', style: const TextStyle(fontWeight: FontWeight.bold))),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(onPressed: () => _seekBy(-30), icon: const Icon(Icons.replay_30), tooltip: 'رجوع 30 ثانية'),
            IconButton(onPressed: () => _seekBy(-10), icon: const Icon(Icons.replay_10), tooltip: 'رجوع 10 ثوانٍ'),
            FilledButton.icon(onPressed: _togglePlayback, icon: Icon(_room['status'] == 'playing' ? Icons.pause : Icons.play_arrow), label: Text(_room['status'] == 'playing' ? 'إيقاف مؤقت' : 'تشغيل للجميع')),
            IconButton(onPressed: () => _seekBy(10), icon: const Icon(Icons.forward_10), tooltip: 'تقديم 10 ثوانٍ'),
            IconButton(onPressed: () => _seekBy(30), icon: const Icon(Icons.forward_30), tooltip: 'تقديم 30 ثانية'),
           ]),
          const Padding(padding: EdgeInsets.only(top: 4), child: Text('التحكم بالتشغيل والتقديم متاح لكل أعضاء الغرفة.', style: TextStyle(fontSize: 11))),
          const SizedBox(height: 8),
          if (_qualityOptions.isNotEmpty) Wrap(alignment: WrapAlignment.center, spacing: 8, children: [const Text('الجودة'), DropdownButton<String>(value: _qualityOptions.any((q) => q['label'] == _selectedQuality) ? _selectedQuality : 'تلقائي', items: [const DropdownMenuItem(value: 'تلقائي', child: Text('تلقائي')), ..._qualityOptions.map((q) => DropdownMenuItem(value: q['label'], child: Text(q['label']!)))], onChanged: (v) { final q = _qualityOptions.where((x) => x['label'] == v).firstOrNull; if (q != null) _selectQuality(q); })]),
          Wrap(alignment: WrapAlignment.center, spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [const Text('سرعة التشغيل للجميع'), DropdownButton<double>(value: _playbackSpeed, items: const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((v) => DropdownMenuItem(value: v, child: Text('${v}x'))).toList(), onChanged: (v) { if (v != null) _setPlaybackSpeed(v); }), if (_isHost) TextButton.icon(onPressed: _changeRoomUrl, icon: const Icon(Icons.swap_horiz), label: const Text('الحلقة التالية'))]),
        ]))),
        const SizedBox(height: 8),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(children: [
              Icon(Icons.forum_rounded, color: _watchBrand),
              SizedBox(width: 8),
              Text('دردشة غرفة المشاهدة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ]),
            const SizedBox(height: 8),
            SizedBox(height: 280, child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _watchDb.collection('watchRooms').doc(widget.roomId)
                  .collection('messages').orderBy('createdAt', descending: true).limit(60).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) return const Center(child: Text('تعذر تحميل دردشة الغرفة.'));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final messages = snapshot.data!.docs;
                if (messages.isEmpty) return const Center(child: Text('ابدأوا الحديث أثناء المشاهدة 🎬'));
                return ListView.builder(
                  reverse: true,
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final item = messages[index].data();
                    final mine = item['senderUid'] == _uid;
                    return Align(
                      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                        constraints: const BoxConstraints(maxWidth: 280),
                        decoration: BoxDecoration(
                          color: mine ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (!mine) Text(item['senderName'] as String? ?? 'عضو',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          if (item['type'] == 'image' && (item['mediaUrl'] as String? ?? '').startsWith('https://')) ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(item['mediaUrl'] as String, width: 210, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Text('تعذر عرض الصورة')))
                          else if (item['type'] == 'voice' && (item['mediaUrl'] as String? ?? '').startsWith('https://')) Row(mainAxisSize: MainAxisSize.min, children: [IconButton(onPressed: () async { try { await _roomVoicePlayer.setUrl(item['mediaUrl'] as String); await _roomVoicePlayer.play(); } catch (_) { if (mounted) setState(() => _error = 'تعذر تشغيل الفويس.'); } }, icon: const Icon(Icons.play_circle_fill)), Text('فويس • ${item['durationSeconds'] ?? 0} ث')])
                          else Text(item['text'] as String? ?? ''),
                          if (item['type'] == 'text' || item['type'] == 'sticker')
                            Wrap(spacing: 4, runSpacing: 2, children: ['❤️','😂','😍','👏','😮','🔥'].map((emoji) {
                              final raw = item['reactions'];
                              final reactions = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
                              final count = reactions.values.where((value) => value == emoji).length;
                              final selected = reactions[_uid] == emoji;
                              if (count == 0 && !selected) return const SizedBox.shrink();
                              return ActionChip(visualDensity: VisualDensity.compact, label: Text('$emoji $count'), onPressed: () => _toggleMessageReaction(messages[index].id, selected ? emoji : null, emoji));
                            }).toList()),
                          if (item['type'] == 'text' || item['type'] == 'sticker')
                            Align(alignment: AlignmentDirectional.centerStart, child: PopupMenuButton<String>(tooltip: 'تفاعل', onSelected: (emoji) {
                              final raw = item['reactions'];
                              final reactions = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
                              _toggleMessageReaction(messages[index].id, reactions[_uid] as String?, emoji);
                            }, itemBuilder: (_) => ['❤️','😂','😍','👏','😮','🔥'].map((emoji) => PopupMenuItem(value: emoji, child: Text(emoji))).toList(), child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.add_reaction_outlined, size: 18))),),
                        ]),
                      ),
                    );
                  },
                );
              },
            )),
            const SizedBox(height: 8),
            Row(children: [
              IconButton(tooltip: 'إرسال صورة', onPressed: _sendingChat ? null : _sendRoomImage, icon: const Icon(Icons.image_outlined)),
              IconButton(tooltip: _recordingRoomVoice ? 'إيقاف وإرسال الفويس' : 'تسجيل فويس', onPressed: _sendingChat ? null : _toggleRoomVoice, color: _recordingRoomVoice ? Colors.red : null, icon: Icon(_recordingRoomVoice ? Icons.stop_circle : Icons.mic)),
              Expanded(child: TextField(
                controller: _chatText,
                minLines: 1,
                maxLines: 3,
                maxLength: 500,
                decoration: const InputDecoration(hintText: 'اكتب رسالة لأعضاء الغرفة...', counterText: '', border: OutlineInputBorder()),
                onSubmitted: (_) => _sendRoomMessage(),
              )),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'إرسال الرسالة',
                onPressed: _sendingChat ? null : _sendRoomMessage,
                icon: _sendingChat
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ]),
          ],
        ))),
        const Padding(padding: EdgeInsets.all(8), child: Text('ملاحظة: المزامنة تعتمد على سرعة الإنترنت، وقد يظهر فرق بسيط بين الأجهزة. بعض مقاطع YouTube تمنع التضمين، وروابط البث يجب أن تكون مباشرة ومصرّحاً بمشاركتها.', style: TextStyle(fontSize: 12))),
        ]),
      ),
    ),
  );
}


class _WatchPartyFullscreenPage extends StatefulWidget {
  final FlutterIjkPlayer? ijkPlayer;
  final Player? mediaKitPlayer;
  final VideoController? mediaKitVideo;
  final YoutubePlayerController? youtube;
  final VideoPlayerController? video;
  final WebViewController? web;
  final bool isYoutube;
  final bool isWeb;
  final Future<void> Function(int) onSeek;
  final Future<void> Function(Duration) onSeekTo;
  final Future<void> Function() onToggle;
  final Future<void> Function(double) onSpeed;
  final double speed;
  final List<Map<String, String>> qualities;
  final String selectedQuality;
  final Future<void> Function(Map<String, String>) onQuality;
  const _WatchPartyFullscreenPage({required this.ijkPlayer, required this.mediaKitPlayer, required this.mediaKitVideo, required this.youtube, required this.video, required this.web, required this.isYoutube, required this.isWeb, required this.onSeek, required this.onSeekTo, required this.onToggle, required this.onSpeed, required this.speed, required this.qualities, required this.selectedQuality, required this.onQuality});
  @override State<_WatchPartyFullscreenPage> createState() => _WatchPartyFullscreenPageState();
}
class _WatchPartyFullscreenPageState extends State<_WatchPartyFullscreenPage> {
  Timer? _hideTimer;
  bool _controlsVisible = true;
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _scheduleHide();
  }
  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && (widget.isWeb || widget.ijkPlayer?.state.isPlaying == true || widget.mediaKitPlayer?.state.playing == true || widget.video?.value.isPlaying == true || widget.youtube?.value.playerState == PlayerState.playing)) setState(() => _controlsVisible = false);
    });
  }
  void _reveal() { if (!_controlsVisible && mounted) setState(() => _controlsVisible = true); _scheduleHide(); }
  String _time(Duration d) { final s=d.inSeconds; final h=s~/3600; final m=(s%3600)~/60; final sec=s%60; return h>0 ? '${h}:${m.toString().padLeft(2,'0')}:${sec.toString().padLeft(2,'0')}' : '${m}:${sec.toString().padLeft(2,'0')}'; }
  @override
  void dispose() {
    _hideTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _reveal,
      child: Stack(fit: StackFit.expand, children: [
        Center(child: widget.isWeb && widget.web != null
          ? WebViewWidget(controller:widget.web!)
          : widget.isYoutube && widget.youtube != null
          ? YoutubePlayer(controller: widget.youtube!, aspectRatio: 16/9)
          : widget.mediaKitVideo != null
            ? Video(controller: widget.mediaKitVideo!)
          : widget.ijkPlayer != null
            ? FlutterIjkView(player: widget.ijkPlayer!, color: Colors.black)
          : widget.video?.value.isInitialized == true
            ? FittedBox(fit: BoxFit.contain, child: SizedBox(width: MediaQuery.of(context).size.height * widget.video!.value.aspectRatio, height: MediaQuery.of(context).size.height, child: VideoPlayer(widget.video!)))
            : const CircularProgressIndicator()),
        if (_controlsVisible) ...[
          Positioned(top: 0, left: 0, right: 0, child: Container(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter,end: Alignment.bottomCenter,colors:[Colors.black87,Colors.transparent])),
            child: Row(children: [
              IconButton.filledTonal(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.fullscreen_exit), tooltip: 'إغلاق ملء الشاشة'),
              const Spacer(),
              const Text('مشاهدة متزامنة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ]),
          )),
          Positioned(bottom: 0, left: 0, right: 0, child: Container(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter,end: Alignment.topCenter,colors:[Colors.black87,Colors.transparent])),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!widget.isYoutube && !widget.isWeb && widget.ijkPlayer != null)
                StreamBuilder<Duration>(stream: widget.ijkPlayer!.onCurrentPosUpdate, initialData: widget.ijkPlayer!.currentPos, builder: (context, snapshot) {
                  final pos = snapshot.data ?? Duration.zero;
                  final duration = widget.ijkPlayer!.value.duration;
                  final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
                  return Slider(min: 0, max: maxMs.toDouble(), value: pos.inMilliseconds.clamp(0, maxMs).toDouble(), onChanged: (v) => widget.ijkPlayer!.seekTo(v.round()), onChangeEnd: (v) => widget.onSeekTo(Duration(milliseconds: v.round())));
                }),
              if (!widget.isYoutube && !widget.isWeb && widget.mediaKitPlayer != null)
                StreamBuilder<Duration>(stream: widget.mediaKitPlayer!.stream.position, initialData: widget.mediaKitPlayer!.state.position, builder: (context, snapshot) {
                  final pos = snapshot.data ?? Duration.zero;
                  final duration = widget.mediaKitPlayer!.state.duration;
                  final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
                  return Slider(min: 0, max: maxMs.toDouble(), value: pos.inMilliseconds.clamp(0, maxMs).toDouble(), onChanged: (v) => widget.mediaKitPlayer!.seek(Duration(milliseconds: v.round())), onChangeEnd: (v) => widget.onSeekTo(Duration(milliseconds: v.round())));
                }),
              if (!widget.isYoutube && !widget.isWeb && widget.video?.value.isInitialized == true)
                ValueListenableBuilder<VideoPlayerValue>(valueListenable: widget.video!, builder: (context,value,_) {
                  final duration=value.duration; final pos=value.position>duration?duration:value.position;
                  return Column(children: [
                    SliderTheme(data: SliderTheme.of(context).copyWith(trackHeight:4,activeTrackColor:_watchBrand,inactiveTrackColor:Colors.white38,thumbColor:Colors.white,overlayColor:_watchBrand.withValues(alpha:.2)),
                      child: Slider(min:0,max:duration.inMilliseconds>0?duration.inMilliseconds.toDouble():1,value:pos.inMilliseconds.clamp(0,duration.inMilliseconds>0?duration.inMilliseconds:1).toDouble(),onChanged:(v)=>widget.video!.seekTo(Duration(milliseconds:v.round())),onChangeEnd:(v)=>widget.onSeekTo(Duration(milliseconds:v.round())))),
                    Row(children:[Text(_time(pos),style:const TextStyle(color:Colors.white,fontSize:12)),const Spacer(),Text('-${_time(duration-pos)}',style:const TextStyle(color:Colors.white,fontSize:12))]),
                  ]);
                }),
              if(!widget.isWeb) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton.filledTonal(onPressed: () => widget.onSeek(-30), icon: const Icon(Icons.replay_30)),
                const SizedBox(width:18),
                IconButton.filled(onPressed: () { widget.onToggle(); _scheduleHide(); }, icon: Icon(widget.mediaKitPlayer?.state.playing == true || widget.video?.value.isPlaying == true || widget.youtube?.value.playerState == PlayerState.playing ? Icons.pause : Icons.play_arrow), iconSize:32),
                const SizedBox(width:18),
                IconButton.filledTonal(onPressed: () => widget.onSeek(30), icon: const Icon(Icons.forward_30)),
                const SizedBox(width:20),
                DropdownButton<double>(value:widget.speed,dropdownColor:Colors.black87,style:const TextStyle(color:Colors.white),items:const [0.5,0.75,1.0,1.25,1.5,2.0].map((v)=>DropdownMenuItem(value:v,child:Text('${v}x'))).toList(),onChanged:(v){if(v!=null)widget.onSpeed(v);}),
                if(widget.qualities.isNotEmpty) ...[
                  const SizedBox(width:12),
                  PopupMenuButton<String>(tooltip:'جودة الفيديو',color:const Color(0xFF252525),onSelected:(label){final q=widget.qualities.where((x)=>x['label']==label).isEmpty ? null : widget.qualities.firstWhere((x)=>x['label']==label);if(q!=null)widget.onQuality(q);},itemBuilder:(_)=>widget.qualities.map((q)=>PopupMenuItem(value:q['label'],child:Text(q['label']!,style:const TextStyle(color:Colors.white)))).toList(),child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[const Icon(Icons.hd,color:Colors.white),const SizedBox(width:4),Text(widget.selectedQuality,style:const TextStyle(color:Colors.white))]))),
                ],
              ]),
            ]),
          )),
        ],
      ]),
    ),
  );
}

 
class _RoomCodeJoinCard extends StatefulWidget {
  const _RoomCodeJoinCard({required this.onJoin});
  final Future<void> Function(String code) onJoin;

  @override
  State<_RoomCodeJoinCard> createState() => _RoomCodeJoinCardState();
}

class _RoomCodeJoinCardState extends State<_RoomCodeJoinCard> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رمز الغرفة المكوّن من 6 أرقام.')),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await widget.onJoin(code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'عندك رمز غرفة؟',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        hintText: 'أدخل الرمز المكوّن من 6 أرقام',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _join,
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('دخول'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}
