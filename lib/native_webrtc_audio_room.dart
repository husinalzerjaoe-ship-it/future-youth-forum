import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Independent audio-only WebRTC room. Firestore is used only for SDP/ICE
/// signaling; media itself is peer-to-peer. The host is the mesh relay point.
class NativeWebRtcAudioRoomPage extends StatefulWidget {
  const NativeWebRtcAudioRoomPage({super.key, required this.roomId, this.collectionName = 'syncedRepositoryRooms'});
  final String roomId;
  final String collectionName;
  @override
  State<NativeWebRtcAudioRoomPage> createState() => _NativeWebRtcAudioRoomPageState();
}

class _NativeWebRtcAudioRoomPageState extends State<NativeWebRtcAudioRoomPage> {
  final _db = FirebaseFirestore.instance;
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _iceSubs = {};
  final Set<String> _handled = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _callsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _ownCallSub;
  MediaStream? _local;
  bool _host = false, _muted = false, _speakerOn = true, _starting = true;
  String? _error;
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  DocumentReference<Map<String, dynamic>> get _room =>
      _db.collection(widget.collectionName).doc(widget.roomId);
  CollectionReference<Map<String, dynamic>> get _calls => _room.collection('voiceCalls');

  Map<String, dynamic> get _configuration => {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  @override
  void initState() { super.initState(); _start(); }

  Future<void> _start() async {
    try {
      if (_uid.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final room = await _room.get();
      if (!room.exists || room.data()?['active'] != true) {
        throw Exception('الغرفة غير موجودة أو مغلقة.');
      }
      _host = room.data()?['hostUid'] == _uid;
      final member = widget.collectionName == 'watchRooms'
          ? await _room.collection('participants').doc(_uid).get()
          : await _room.collection('members').doc(_uid).get();
      if (!member.exists ||
          (widget.collectionName != 'watchRooms' && member.data()?['active'] != true)) {
        throw Exception('يجب دخول غرفة المشاهدة أولاً.');
      }
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': false,
      });
      await Helper.setSpeakerphoneOn(true);
      if (_host) {
        _callsSub = _calls.snapshots().listen(_onCalls, onError: _showError);
      } else {
        await _createHostCall();
      }
      if (mounted) setState(() => _starting = false);
    } catch (e) {
      if (mounted) setState(() { _error = e.toString(); _starting = false; });
    }
  }

  Future<RTCPeerConnection> _newPeer(String peerUid, {required bool caller}) async {
    final pc = await createPeerConnection(_configuration);
    for (final track in _local?.getTracks() ?? <MediaStreamTrack>[]) {
      await pc.addTrack(track, _local!);
    }
    pc.onIceCandidate = (candidate) async {
      if (candidate.candidate == null) return;
      final side = caller ? 'callerCandidates' : 'calleeCandidates';
      try {
        await _calls.doc(peerUid).collection(side).add({
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    };
    pc.onConnectionState = (state) {
      if (mounted) setState(() {});
    };
    _peers[peerUid] = pc;
    return pc;
  }

  Future<void> _createHostCall() async {
    final ref = _calls.doc(_uid);
    final pc = await _newPeer(_uid, caller: true);
    final offer = await pc.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': false});
    await pc.setLocalDescription(offer);
    await ref.set({
      'callerUid': _uid,
      'offer': {'type': offer.type, 'sdp': offer.sdp},
      'status': 'offered',
      'createdAt': FieldValue.serverTimestamp(),
    });
    _ownCallSub = ref.snapshots().listen((snap) async {
      final data = snap.data();
      final answer = data?['answer'];
      if (answer is Map && answer['sdp'] is String &&
          (await pc.getRemoteDescription()) == null) {
        await pc.setRemoteDescription(RTCSessionDescription(
          answer['sdp'] as String, answer['type']?.toString() ?? 'answer'));
      }
    }, onError: _showError);
    _iceSubs[_uid] = ref.collection('calleeCandidates').snapshots().listen((snap) async {
      for (final change in snap.docChanges.where((c) => c.type == DocumentChangeType.added)) {
        final d = change.doc.data();
        try {
          await pc.addCandidate(RTCIceCandidate(
            d['candidate']?.toString(), d['sdpMid']?.toString(),
            (d['sdpMLineIndex'] as num?)?.toInt()));
        } catch (_) {}
      }
    });
  }

  Future<void> _onCalls(QuerySnapshot<Map<String, dynamic>> snapshot) async {
    for (final change in snapshot.docChanges) {
      final uid = change.doc.id;
      if (change.type == DocumentChangeType.removed) {
        final departed = _peers.remove(uid);
        await departed?.close();
        await _iceSubs.remove(uid)?.cancel();
        await _iceSubs.remove('callee-$uid')?.cancel();
        if (mounted) setState(() {});
        continue;
      }
      if (uid == _uid || _handled.contains(uid)) continue;
      final data = change.doc.data();
      final offer = data['offer'];
      if (offer is! Map || offer['sdp'] is! String) continue;
      _handled.add(uid);
      try {
        final pc = await _newPeer(uid, caller: false);
        await pc.setRemoteDescription(RTCSessionDescription(
          offer['sdp'] as String, offer['type']?.toString() ?? 'offer'));
        final answer = await pc.createAnswer({'offerToReceiveAudio': true, 'offerToReceiveVideo': false});
        await pc.setLocalDescription(answer);
        await change.doc.reference.update({
          'answer': {'type': answer.type, 'sdp': answer.sdp},
          'status': 'connected',
          'answeredAt': FieldValue.serverTimestamp(),
        });
        _iceSubs[uid] = change.doc.reference.collection('callerCandidates').snapshots().listen((snap) async {
          for (final c in snap.docChanges.where((x) => x.type == DocumentChangeType.added)) {
            final d = c.doc.data();
            try { await pc.addCandidate(RTCIceCandidate(d['candidate']?.toString(), d['sdpMid']?.toString(), (d['sdpMLineIndex'] as num?)?.toInt())); } catch (_) {}
          }
        });
      } catch (e) {
        _handled.remove(uid);
        _showError(e);
      }
    }
    if (mounted) setState(() {});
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
    try {
      await _ownCallSub?.cancel();
      await _callsSub?.cancel();
      for (final sub in _iceSubs.values) { await sub.cancel(); }
      for (final pc in _peers.values) { await pc.close(); }
      _peers.clear();
      await _local?.dispose();
      _local = null;
      if (!_host && _uid.isNotEmpty) await _calls.doc(_uid).delete();
    } catch (_) {}
  }

  @override
  void dispose() {
    _ownCallSub?.cancel();
    _callsSub?.cancel();
    for (final sub in _iceSubs.values) { sub.cancel(); }
    for (final pc in _peers.values) { pc.close(); }
    _local?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('اتصال صوتي مستقل')),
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
                Text(_host ? 'أنت مضيف الاتصال الصوتي' : 'متصل بغرفة الصوت', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text('اتصالات نشطة: ${_peers.values.where((p) => p.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected).length}'),
                const SizedBox(height: 20),
                Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
                  FilledButton.icon(
                    onPressed: _toggleMute,
                    icon: Icon(_muted ? Icons.mic_off : Icons.mic),
                    label: Text(_muted ? 'تشغيل المايك' : 'كتم المايك'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _toggleSpeaker,
                    icon: Icon(_speakerOn ? Icons.volume_up : Icons.hearing_disabled),
                    label: Text(_speakerOn ? 'السماعة الخارجية' : 'سماعة الهاتف'),
                  ),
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
