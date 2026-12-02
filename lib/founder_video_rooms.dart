import 'dart:math';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'media_upload_service.dart';

const _videoFounderEmail = 'husinalzerjaoe@gmail.com';
final _videoDb = FirebaseFirestore.instance;

class FounderVideoRoomsPage extends StatefulWidget {
  const FounderVideoRoomsPage({super.key});
  @override State<FounderVideoRoomsPage> createState() => _FounderVideoRoomsPageState();
}
class _FounderVideoRoomsPageState extends State<FounderVideoRoomsPage> {
  final _code = TextEditingController();
  bool _busy = false;
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  bool get _founder => FirebaseAuth.instance.currentUser?.email?.toLowerCase() == _videoFounderEmail;
  String _newCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
  }
  String _hash(String code) => sha256.convert(utf8.encode(code.trim().toUpperCase())).toString();

  Future<void> _create() async {
    if (!_founder || _busy) return;
    final name = TextEditingController(text: 'غرفة فيديو جديدة');
    final title = await showDialog<String>(context: context, builder: (c) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(title: const Text('إنشاء غرفة خاصة'),
        content: TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'اسم الغرفة')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, name.text.trim()), child: const Text('إنشاء'))])));
    if (title == null || title.isEmpty) return;
    setState(() => _busy = true);
    try {
      final user = FirebaseAuth.instance.currentUser!;
      final profile = await _videoDb.collection('publicProfiles').doc(_uid).get();
      final code = _newCode();
      final room = _videoDb.collection('videoRooms').doc();
      final batch = _videoDb.batch();
      batch.set(room, {'title': title, 'ownerId': _uid,
        'ownerName': profile.data()?['name'] ?? user.displayName ?? 'Alfredo',
        'memberCount': 1, 'memberIds': [_uid], 'active': true, 'createdAt': FieldValue.serverTimestamp()});
      batch.set(room.collection('members').doc(_uid), {'uid': _uid, 'role': 'owner', 'joinedAt': FieldValue.serverTimestamp()});
      batch.set(_videoDb.collection('videoRoomInvites').doc(_hash(code)),
        {'roomId': room.id, 'ownerId': _uid, 'active': true, 'createdAt': FieldValue.serverTimestamp()});
      await batch.commit();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(title: const Text('رمز الغرفة الخاص'),
          content: SelectableText(code + '\n\nانسخه وشاركه فقط مع الأشخاص المسموح لهم بالدخول.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('حفظ الرمز'))])));
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => FounderVideoRoomPage(roomId: room.id, title: title, owner: true)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل إنشاء الغرفة: ' + e.toString())));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _join() async {
    _code.clear();
    final code = await showDialog<String>(context: context, builder: (c) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(title: const Text('دخول برمز الغرفة'),
        content: TextField(controller: _code, maxLength: 12, textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'رمز الدخول')),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, _code.text.trim().toUpperCase()), child: const Text('دخول'))])));
    if (code == null || code.length != 12 || _busy) return;
    setState(() => _busy = true);
    try {
      final invite = await _videoDb.collection('videoRoomInvites').doc(_hash(code)).get();
      if (!invite.exists || invite.data()?['active'] != true) throw StateError('الرمز غير صحيح أو ملغي.');
      final roomId = invite.data()!['roomId'] as String;
      final room = _videoDb.collection('videoRooms').doc(roomId);
      final batch = _videoDb.batch();
      batch.set(room.collection('members').doc(_uid), {'uid': _uid, 'role': 'member', 'inviteHash': _hash(code), 'joinedAt': FieldValue.serverTimestamp()});
      batch.update(room, {'memberIds': FieldValue.arrayUnion([_uid]), 'memberCount': FieldValue.increment(1)});
      await batch.commit();
      final snap = await room.get();
      if (!snap.exists || snap.data()?['active'] != true) throw StateError('الغرفة مغلقة.');
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => FounderVideoRoomPage(
        roomId: roomId, title: snap.data()?['title'] as String? ?? 'غرفة فيديو', owner: false)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الدخول: ' + e.toString())));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override void dispose() { _code.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl,
    child: Scaffold(appBar: AppBar(title: const Text('غرف الفيديو الخاصة')),
      body: Column(children: [
        Card(margin: const EdgeInsets.all(14), child: Padding(padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('غرف فيديو مغلقة برمز', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const Text('الفيديوهات والمراسلات لا تظهر إلا لأعضاء الغرفة.'),
            if (_founder) FilledButton.icon(onPressed: _busy ? null : _create,
              icon: const Icon(Icons.add), label: const Text('إنشاء غرفة (للمؤسس فقط)')),
            OutlinedButton.icon(onPressed: _busy ? null : _join,
              icon: const Icon(Icons.lock_open), label: const Text('دخول برمز')),
            if (_busy) const LinearProgressIndicator(),
          ]))),
        const Padding(padding: EdgeInsets.all(12), child: Align(alignment: Alignment.centerRight,
          child: Text('الغرف التي انضممت إليها', style: TextStyle(fontWeight: FontWeight.bold)))),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream: _videoDb.collection('videoRooms').where('memberIds', arrayContains: _uid).snapshots(),
          builder: (c,s) {
            if (s.hasError) return Center(child: Text('تعذر تحميل الغرف: ' + s.error.toString()));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            return ListView(children: s.data!.docs.map((d) => FutureBuilder<DocumentSnapshot<Map<String,dynamic>>>(
              future: d.reference.collection('members').doc(_uid).get(),
              builder: (c,m) {
                if (m.data?.exists != true) return const SizedBox.shrink();
                final data = d.data();
                return ListTile(leading: const CircleAvatar(child: Icon(Icons.video_library)),
                  title: Text(data['title'] as String? ?? 'غرفة'),
                  subtitle: Text('منشئ الغرفة: ' + (data['ownerName'] as String? ?? 'عضو')),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) =>
                    FounderVideoRoomPage(roomId: d.id, title: data['title'] as String? ?? 'غرفة', owner: data['ownerId'] == _uid))));
              })).toList());
          })),
      ])));
}

class FounderVideoRoomPage extends StatefulWidget {
  final String roomId, title;
  final bool owner;
  const FounderVideoRoomPage({super.key, required this.roomId, required this.title, required this.owner});
  @override State<FounderVideoRoomPage> createState() => _FounderVideoRoomPageState();
}
class _FounderVideoRoomPageState extends State<FounderVideoRoomPage> {
  final _message = TextEditingController();
  bool _uploading = false;
  int _done = 0, _total = 0;
  double _progress = 0;
  String? _error;
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  CollectionReference<Map<String,dynamic>> get _videos => _videoDb.collection('videoRooms').doc(widget.roomId).collection('videos');
  CollectionReference<Map<String,dynamic>> get _messages => _videoDb.collection('videoRooms').doc(widget.roomId).collection('messages');

  Future<void> _uploadMany() async {
    if (!widget.owner || _uploading) return;
    final result = await FilePicker.platform.pickFiles(type: FileType.video, allowMultiple: true);
    if (result == null || result.files.isEmpty) return;
    final files = result.files.where((f) => f.path != null).toList();
    if (files.isEmpty) return;
    setState(() { _uploading = true; _done = 0; _total = files.length; _progress = 0; _error = null; });
    int success = 0;
    for (final file in files) {
      try {
        final url = await uploadForumMedia(XFile(file.path!, name: file.name), folder: 'video-rooms',
          roomId: widget.roomId, onProgress: (p) { if (mounted) setState(() => _progress = p); });
        await _videos.add({'title': file.name, 'fileName': file.name, 'videoUrl': url,
          'ownerId': _uid, 'createdAt': FieldValue.serverTimestamp()});
        success++;
      } catch (e) { _error = 'فشل ' + file.name + ': ' + e.toString(); }
      if (mounted) setState(() => _done++);
    }
    if (mounted) {
      setState(() => _uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('اكتمل رفع ' + success.toString() + ' من ' + files.length.toString() + ' فيديو')));
    }
  }

  Future<void> _send() async {
    final text = _message.text.trim(); if (text.isEmpty) return;
    _message.clear();
    try { await _messages.add({'text': text, 'senderId': _uid,
      'senderName': FirebaseAuth.instance.currentUser?.displayName ?? 'عضو',
      'createdAt': FieldValue.serverTimestamp()}); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر الإرسال: ' + e.toString()))); }
  }
  @override void dispose() { _message.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl,
    child: Scaffold(appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        if (widget.owner) Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: double.infinity,
          child: FilledButton.icon(onPressed: _uploading ? null : _uploadMany,
            icon: const Icon(Icons.video_library), label: const Text('اختيار أكثر من 50 فيديو دفعة واحدة')))),
        if (_uploading) Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Column(children: [
          LinearProgressIndicator(value: _total == 0 ? null : (_done + _progress) / _total),
          Text('رفع $_done من $_total فيديو • ' + (_progress * 100).round().toString() + '%'),
        ])),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.orange))),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream: _videos.orderBy('createdAt', descending: true).snapshots(),
          builder: (c,s) {
            if (s.hasError) return Center(child: Text('تعذر تحميل الفيديوهات: ' + s.error.toString()));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.docs.isEmpty) return const Center(child: Text('الغرفة فارغة. أضف فيديوهاتك.'));
            return ListView(children: s.data!.docs.map((d) => Card(child: ExpansionTile(
              title: Text(d.data()['title'] as String? ?? 'فيديو'),
              leading: const Icon(Icons.play_circle_outline),
              children: [Padding(padding: const EdgeInsets.all(12), child: SizedBox(height: 230,
                child: _PrivateRoomVideo(url: d.data()['videoUrl'] as String))),
                if (widget.owner) TextButton.icon(onPressed: () => d.reference.delete(),
                  icon: const Icon(Icons.delete_outline), label: const Text('حذف الفيديو'))]))).toList());
          })),
        const Divider(height: 1),
        const Padding(padding: EdgeInsets.all(6), child: Text('مراسلة الغرفة', style: TextStyle(fontWeight: FontWeight.bold))),
        SizedBox(height: 170, child: StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream: _messages.orderBy('createdAt', descending: true).limit(80).snapshots(),
          builder: (c,s) {
            if (s.hasError) return const Center(child: Text('تعذر تحميل الرسائل'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            return ListView(reverse: true, children: s.data!.docs.map((d) => ListTile(dense: true,
              title: Text(d.data()['senderName'] as String? ?? 'عضو'),
              subtitle: Text(d.data()['text'] as String? ?? ''))).toList());
          })),
        Padding(padding: const EdgeInsets.all(8), child: Row(children: [
          Expanded(child: TextField(controller: _message, decoration: const InputDecoration(hintText: 'اكتب رسالة...'))),
          IconButton.filled(onPressed: _send, icon: const Icon(Icons.send)),
        ])),
      ])));
}

class _PrivateRoomVideo extends StatefulWidget {
  final String url;
  const _PrivateRoomVideo({required this.url});
  @override State<_PrivateRoomVideo> createState() => _PrivateRoomVideoState();
}
class _PrivateRoomVideoState extends State<_PrivateRoomVideo> {
  late final VideoPlayerController _player = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  @override void initState() { super.initState(); _player.initialize().then((_) { if (mounted) setState(() {}); }); }
  @override void dispose() { _player.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => _player.value.isInitialized
    ? Column(children: [Expanded(child: AspectRatio(aspectRatio: _player.value.aspectRatio, child: VideoPlayer(_player))),
      VideoProgressIndicator(_player, allowScrubbing: true),
      IconButton(onPressed: () => setState(() => _player.value.isPlaying ? _player.pause() : _player.play()),
        icon: Icon(_player.value.isPlaying ? Icons.pause : Icons.play_arrow))])
    : const Center(child: CircularProgressIndicator());
}
