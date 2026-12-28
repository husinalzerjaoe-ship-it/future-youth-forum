import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Audio-only peer mesh. Firestore carries signaling only; audio travels over
/// WebRTC. For N participants every pair negotiates one connection.
class NativeWebRtcAudioRoomPage extends StatefulWidget {
  const NativeWebRtcAudioRoomPage({
    super.key,
    required this.roomId,
    this.collectionName = 'syncedRepositoryRooms',
  });
  final String roomId;
  final String collectionName;
  @override
  State<NativeWebRtcAudioRoomPage> createState() => _NativeWebRtcAudioRoomPageState();
}

class _NativeWebRtcAudioRoomPageState extends State<NativeWebRtcAudioRoomPage> {
  final _db = FirebaseFirestore.instance;
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _iceSubs = {};
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>> _callSubs = {};
  final Map<String, List<RTCIceCandidate>> _pendingIce = {};
  final Set<String> _handledOffers = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _membersSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _callsSub;
  MediaStream? _local;
  Set<String> _members = {};
  bool _muted = false, _speakerOn = true, _starting = true, _leaving = false;
  String? _error;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  DocumentReference<Map<String, dynamic>> get _room => _db.collection(widget.collectionName).doc(widget.roomId);
  CollectionReference<Map<String, dynamic>> get _calls => _room.collection('voiceCalls');
  bool get _legacy => widget.collectionName == 'watchRooms';
  static const _turnUrls = String.fromEnvironment('WEBRTC_TURN_URLS');
  static const _turnUsername = String.fromEnvironment('WEBRTC_TURN_USERNAME');
  static const _turnCredential = String.fromEnvironment('WEBRTC_TURN_CREDENTIAL');
  bool get _turnConfigured => _turnUrls.trim().isNotEmpty &&
      _turnUsername.trim().isNotEmpty && _turnCredential.trim().isNotEmpty;
  Map<String, dynamic> get _configuration => {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      if (_turnConfigured)
        {
          'urls': _turnUrls.split(RegExp(r'[,;]')).map((v) => v.trim()).where((v) => v.isNotEmpty).toList(),
          'username': _turnUsername,
          'credential': _turnCredential,
        },
    ],
    'sdpSemantics': 'unified-plan',
    'iceCandidatePoolSize': 4,
  };

  String _callId(String a, String b) {
    final ids = [a, b]..sort();
    return '${ids[0]}__${ids[1]}';
  }

  @override
  void initState() { super.initState(); _start(); }

  Future<void> _start() async {
    try {
      if (_uid.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final room = await _room.get();
      if (!mounted || _leaving) return;
      final roomData = room.data() ?? <String, dynamic>{};
      final isRepositoryRoom = widget.collectionName == 'syncedRepositoryRooms';
      final isClosed = _legacy
          ? roomData['active'] == false
          : isRepositoryRoom
              ? roomData['active'] != true
              : roomData['status'] == 'closed' || roomData['status'] == 'finished';
      if (!room.exists || isClosed) throw Exception('الغرفة غير موجودة أو مغلقة.');
      final roomMembers = roomData['members'];
      final hasArrayMembership = !_legacy && roomMembers is List;
      final member = _legacy
          ? await _room.collection('participants').doc(_uid).get()
          : hasArrayMembership
              ? null
              : await _room.collection('members').doc(_uid).get();
      if (!mounted || _leaving) return;
      final isMember = _legacy
          ? member!.exists
          : hasArrayMembership
              ? (roomMembers as List).contains(_uid)
              : member!.exists && member.data()?['active'] == true;
      if (!isMember) {
        throw Exception('يجب أن تكون عضواً في الغرفة أولاً.');
      }
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': false,
      });
      if (!mounted || _leaving) {
        await _local?.dispose();
        _local = null;
        return;
      }
      await Helper.setSpeakerphoneOn(true);
      // Only people who opened the audio screen join the voice mesh.
      // Watching the video room alone must never start a microphone call.
      await _room.collection('voicePresence').doc(_uid).set({
        'uid': _uid,
        'active': true,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted || _leaving) {
        await _room.collection('voicePresence').doc(_uid).delete();
        await _releaseResources(removeSignals: true);
        return;
      }
      _membersSub = _room.collection('voicePresence')
          .where('active', isEqualTo: true).snapshots()
          .listen(_onMembers, onError: _showError);
      _callsSub = _calls.snapshots().listen(_onCalls, onError: _showError);
      if (mounted) setState(() => _starting = false);
    } catch (e) {
      await _releaseResources(removeSignals: false);
      if (mounted) setState(() { _error = e.toString(); _starting = false; });
    }
  }

  Future<void> _releaseResources({required bool removeSignals}) async {
    await _membersSub?.cancel();
    _membersSub = null;
    await _callsSub?.cancel();
    _callsSub = null;
    for (final sub in _callSubs.values) {
      await sub.cancel();
    }
    _callSubs.clear();
    for (final sub in _iceSubs.values) {
      await sub.cancel();
    }
    _iceSubs.clear();
    for (final entry in _peers.entries.toList()) {
      await entry.value.close();
      if (removeSignals) {
        try { await _calls.doc(_callId(_uid, entry.key)).delete(); } catch (_) {}
      }
    }
    _peers.clear();
    _members = {};
    _pendingIce.clear();
    try { await _room.collection('voicePresence').doc(_uid).delete(); } catch (_) {}
    _handledOffers.clear();
    await _local?.dispose();
    _local = null;
  }

  Future<RTCPeerConnection> _newPeer(String peerUid) async {
    final pc = await createPeerConnection(_configuration);
    for (final track in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      await pc.addTrack(track, _local!);
    }
    pc.onIceCandidate = (candidate) async {
      if (candidate.candidate == null) return;
      final caller = _uid.compareTo(peerUid) < 0 ? _uid : peerUid;
      final callee = caller == _uid ? peerUid : _uid;
      final side = _uid == caller ? 'callerCandidates' : 'calleeCandidates';
      try {
        await _calls.doc(_callId(caller, callee)).collection(side).add({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) { _showError(e); }
    };
    pc.onConnectionState = (_) { if (mounted) setState(() {}); };
    _peers[peerUid] = pc;
    return pc;
  }

  Future<void> _onMembers(QuerySnapshot<Map<String, dynamic>> snapshot) async {
    final next = snapshot.docs.map((d) => d.id).where((id) => id != _uid).toSet();
    final departed = _members.difference(next);
    for (final peer in departed) {
      await _closePeer(peer, removeSignal: true);
    }
    _members = next;
    for (final peer in next) {
      // Deterministic offerer prevents two devices negotiating the same pair.
      if (_uid.compareTo(peer) < 0 && !_peers.containsKey(peer)) {
        await _createOffer(peer);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _clearOldCandidates(DocumentReference<Map<String, dynamic>> ref) async {
    for (final side in ['callerCandidates', 'calleeCandidates']) {
      final old = await ref.collection(side).get();
      for (var offset = 0; offset < old.docs.length; offset += 400) {
        final batch = _db.batch();
        for (final doc in old.docs.skip(offset).take(400)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }
  }

  Future<void> _createOffer(String peerUid) async {
    final ref = _calls.doc(_callId(_uid, peerUid));
    try {
      final existing = await ref.get();
      if (existing.exists) {
        final data = existing.data() ?? {};
        if (data['callerUid'] != _uid || data['calleeUid'] != peerUid) return;
        await ref.delete();
      }
      // Firestore does not cascade-delete subcollections with the parent document.
      // Remove stale ICE records before reusing this deterministic pair document.
      await _clearOldCandidates(ref);
      final pc = await _newPeer(peerUid);
      final offer = await pc.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': false});
      // Create the parent signaling document before trickled ICE candidates arrive.
      await ref.set({
        'callerUid': _uid,
        'calleeUid': peerUid,
        'offer': {'type': offer.type, 'sdp': offer.sdp},
        'status': 'offered',
        'createdAt': FieldValue.serverTimestamp(),
      });
      await pc.setLocalDescription(offer);
      _callSubs[peerUid] = ref.snapshots().listen((snap) async {
        final answer = snap.data()?['answer'];
        if (answer is Map && answer['sdp'] is String && await pc.getRemoteDescription() == null) {
          await pc.setRemoteDescription(RTCSessionDescription(
            answer['sdp'] as String, answer['type']?.toString() ?? 'answer'));
          await _flushIce(peerUid, pc);
        }
      }, onError: _showError);
      _listenIce(peerUid, ref, pc, 'calleeCandidates');
    } catch (e) {
      await _closePeer(peerUid, removeSignal: false);
      _showError(e);
    }
  }

  Future<void> _onCalls(QuerySnapshot<Map<String, dynamic>> snapshot) async {
    for (final change in snapshot.docChanges) {
      final data = change.doc.data() ?? <String, dynamic>{};
      final caller = data['callerUid']?.toString() ?? '';
      final callee = data['calleeUid']?.toString() ?? '';
      if (caller.isEmpty || callee != _uid || caller == _uid) continue;
      final peer = caller;
      if (change.type == DocumentChangeType.removed) {
        await _closePeer(peer, removeSignal: false);
        continue;
      }
      final offer = data['offer'];
      if (offer is! Map || offer['sdp'] is! String || _handledOffers.contains(peer)) continue;
      _handledOffers.add(peer);
      try {
        final pc = await _newPeer(peer);
        await pc.setRemoteDescription(RTCSessionDescription(
          offer['sdp'] as String, offer['type']?.toString() ?? 'offer'));
        await _flushIce(peer, pc);
        final answer = await pc.createAnswer({'offerToReceiveAudio': true, 'offerToReceiveVideo': false});
        await pc.setLocalDescription(answer);
        await change.doc.reference.update({
          'answer': {'type': answer.type, 'sdp': answer.sdp},
          'status': 'connected',
          'answeredAt': FieldValue.serverTimestamp(),
        });
        _listenIce(peer, change.doc.reference, pc, 'callerCandidates');
      } catch (e) {
        _handledOffers.remove(peer);
        _showError(e);
      }
    }
    if (mounted) setState(() {});
  }

  void _listenIce(String peer, DocumentReference<Map<String, dynamic>> ref,
      RTCPeerConnection pc, String collection) {
    final key = '$peer:$collection';
    _iceSubs[key]?.cancel();
    _iceSubs[key] = ref.collection(collection).snapshots().listen((snap) async {
      for (final change in snap.docChanges.where((c) => c.type == DocumentChangeType.added)) {
        final d = change.doc.data() ?? <String, dynamic>{};
        final candidate = RTCIceCandidate(
          d['candidate']?.toString(), d['sdpMid']?.toString(),
          (d['sdpMLineIndex'] as num?)?.toInt());
        if (await pc.getRemoteDescription() == null) {
          (_pendingIce[peer] ??= []).add(candidate);
        } else {
          try { await pc.addCandidate(candidate); } catch (_) {}
        }
      }
    }, onError: _showError);
  }

  Future<void> _flushIce(String peer, RTCPeerConnection pc) async {
    final queued = _pendingIce.remove(peer) ?? [];
    for (final candidate in queued) {
      try { await pc.addCandidate(candidate); } catch (_) {}
    }
  }

  Future<void> _closePeer(String peer, {required bool removeSignal}) async {
    await _callSubs.remove(peer)?.cancel();
    for (final key in ['$peer:callerCandidates', '$peer:calleeCandidates']) {
      await _iceSubs.remove(key)?.cancel();
    }
    await _peers.remove(peer)?.close();
    _pendingIce.remove(peer);
    _handledOffers.remove(peer);
    if (removeSignal) {
      final ref = _calls.doc(_callId(_uid, peer));
      try { await ref.delete(); } catch (_) {}
    }
  }

  void _showError(Object e) {
    if (mounted) setState(() => _error = 'مشكلة باتصال الصوت: $e');
  }

  Future<void> _toggleSpeaker() async {
    _speakerOn = !_speakerOn;
    await Helper.setSpeakerphoneOn(_speakerOn);
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    for (final track in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !_muted;
    }
    if (mounted) setState(() {});
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    await _releaseResources(removeSignals: true);
  }

  @override
  void dispose() {
    // Back navigation and system gestures must also release the microphone,
    // signaling listeners, peer connections and voice-presence document.
    unawaited(_leave());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('صوت الغرفة • اتصال مباشر P2P')),
      body: Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: _starting
          ? const CircularProgressIndicator()
          : _error != null
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.mic_off, size: 48),
                const SizedBox(height: 12),
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: () { setState(() { _error = null; _starting = true; }); _start(); }, child: const Text('إعادة المحاولة')),
              ])
            : Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.graphic_eq, size: 64),
                const SizedBox(height: 12),
                Text('اتصال صوتي جماعي مباشر P2P', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'الصوت ينتقل مباشرة بين أجهزة أعضاء الغرفة عبر WebRTC. Firestore يُستخدم لتبادل بيانات الاتصال فقط؛ لا يوجد خادم صوت LiveKit أو خدمة بث صوت مدفوعة. يستخدم التطبيق STUN عام للمساعدة على الاتصال، وقد تحتاج بعض الشبكات الصعبة إلى TURN اختياري.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text('أعضاء الغرفة: ${_members.length + 1} • اتصالات نشطة: ${_peers.values.where((p) => p.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected).length}'),
                Text(_turnConfigured ? 'اتصال مباشر مع دعم TURN' : 'خادم TURN غير مضبوط؛ بعض الشبكات قد تمنع الاتصال', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 20),
                Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
                  FilledButton.icon(onPressed: _toggleMute,
                    icon: Icon(_muted ? Icons.mic_off : Icons.mic),
                    label: Text(_muted ? 'تشغيل المايك' : 'كتم المايك')),
                  OutlinedButton.icon(onPressed: _toggleSpeaker,
                    icon: Icon(_speakerOn ? Icons.volume_up : Icons.hearing_disabled),
                    label: Text(_speakerOn ? 'السماعة الخارجية' : 'سماعة الهاتف')),
                ]),
              ]),
      )),
      floatingActionButton: FloatingActionButton(
        backgroundColor: Colors.red,
        onPressed: () async { await _leave(); if (mounted) Navigator.pop(context); },
        child: const Icon(Icons.call_end),
      ),
    ),
  );
}
