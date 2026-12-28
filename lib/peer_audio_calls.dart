import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'native_webrtc_audio_room.dart';

/// Audio-only peer-to-peer calls for existing game rooms.
/// Signaling is stored in Firestore; the audio stream itself uses WebRTC.
class PeerAudioCallsPage extends StatefulWidget {
  const PeerAudioCallsPage({super.key, this.initialRoom, this.onContinue});

  final String? initialRoom;
  final VoidCallback? onContinue;

  @override
  State<PeerAudioCallsPage> createState() => _PeerAudioCallsPageState();
}

class _PeerAudioCallsPageState extends State<PeerAudioCallsPage> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _openedInitial = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openInitialRoom());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _openInitialRoom() {
    if (_openedInitial || !mounted) return;
    final raw = (widget.initialRoom ?? '').trim();
    if (raw.isEmpty) return;
    _openedInitial = true;
    if (raw.startsWith('arcade_') && raw.length > 7) {
      _openRoom('arcadeRooms', raw.substring(7));
    } else if (raw.startsWith('game_') && raw.length > 5) {
      _openRoom('gameRooms', raw.substring(5));
    } else {
      setState(() => _error = 'صيغة الغرفة غير معروفة. استخدم رمز غرفة الألعاب المكوّن من 6 أرقام.');
    }
  }

  Future<void> _openRoom(String collection, String roomId) async {
    if (!mounted || roomId.isEmpty) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NativeWebRtcAudioRoomPage(
        roomId: roomId,
        collectionName: collection,
      ),
    ));
  }

  Future<void> _joinByCode() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final code = _code.text.trim();
    if (uid == null) {
      setState(() => _error = 'سجّل الدخول أولاً.');
      return;
    }
    if (!RegExp(r'^\d{6}.hasMatch(code)) {
      setState(() => _error = 'أدخل رمزاً من 6 أرقام.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final db = FirebaseFirestore.instance;
      for (final collection in ['arcadeRooms', 'gameRooms']) {
        final result = await db.collection(collection)
            .where('roomCode', isEqualTo: code)
            .where('status', isEqualTo: 'waiting')
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 15));
        if (result.docs.isNotEmpty) {
          final room = result.docs.first;
          final members = room.data()['members'];
          if (members is! List || !members.contains(uid)) {
            throw StateError('الغرفة موجودة لكن حسابك ليس ضمن أعضائها. انضم للغرفة من قسم اللعبة أولاً.');
          }
          _code.clear();
          if (mounted) await _openRoom(collection, room.id);
          return;
        }
      }
      throw StateError('ما لكيت غرفة ألعاب بهذا الرمز.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('مكالمات صوتية مباشرة')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.graphic_eq_rounded, size: 64),
          const SizedBox(height: 12),
          const Text(
            'صوت مباشر بين أعضاء الغرفة',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          const Text(
            'الاتصال صوتي فقط عبر WebRTC من جهاز إلى جهاز. Firestore يُستخدم لإشارات الاتصال، ولا يمر الصوت عبر خادم LiveKit.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(
              labelText: 'رمز غرفة ألعاب أنت عضو فيها',
              border: OutlineInputBorder(),
            ),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _joinByCode,
            icon: const Icon(Icons.mic_rounded),
            label: Text(_busy ? 'جارٍ البحث…' : 'دخول غرفة الصوت'),
          ),
          if (widget.onContinue != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: widget.onContinue,
              child: const Text('العودة إلى المجتمع'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          const Text(
            'ملاحظة: يجب أن تكون عضواً في غرفة اللعبة أولاً. إذا تعذّر الاتصال على بعض الشبكات، قد يحتاج الاتصال إلى TURN اختياري.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    ),
  );
}
).hasMatch(code)) {
      setState(() => _error = 'أدخل رمزاً من 6 أرقام.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final db = FirebaseFirestore.instance;
      for (final collection in ['arcadeRooms', 'gameRooms']) {
        final result = await db.collection(collection)
            .where('roomCode', isEqualTo: code)
            .where('status', isEqualTo: 'waiting')
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 15));
        if (result.docs.isNotEmpty) {
          final room = result.docs.first;
          final members = room.data()['members'];
          if (members is! List || !members.contains(uid)) {
            throw StateError('الغرفة موجودة لكن حسابك ليس ضمن أعضائها. انضم للغرفة من قسم اللعبة أولاً.');
          }
          _code.clear();
          if (mounted) await _openRoom(collection, room.id);
          return;
        }
      }
      throw StateError('ما لكيت غرفة ألعاب بهذا الرمز.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('مكالمات صوتية مباشرة')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.graphic_eq_rounded, size: 64),
          const SizedBox(height: 12),
          const Text(
            'صوت مباشر بين أعضاء الغرفة',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          const Text(
            'الاتصال صوتي فقط عبر WebRTC من جهاز إلى جهاز. Firestore يُستخدم لإشارات الاتصال، ولا يمر الصوت عبر خادم LiveKit.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(
              labelText: 'رمز غرفة ألعاب أنت عضو فيها',
              border: OutlineInputBorder(),
            ),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _joinByCode,
            icon: const Icon(Icons.mic_rounded),
            label: Text(_busy ? 'جارٍ البحث…' : 'دخول غرفة الصوت'),
          ),
          if (widget.onContinue != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: widget.onContinue,
              child: const Text('العودة إلى المجتمع'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          const Text(
            'ملاحظة: يجب أن تكون عضواً في غرفة اللعبة أولاً. إذا تعذّر الاتصال على بعض الشبكات، قد يحتاج الاتصال إلى TURN اختياري.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    ),
  );
}
