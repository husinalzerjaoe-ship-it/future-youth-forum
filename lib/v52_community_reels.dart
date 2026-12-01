import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'media_upload_service.dart';

/// Permanent member clips. Unlike stories, clips do not expire automatically.
class CommunityReelsPage extends StatefulWidget {
  const CommunityReelsPage({super.key});

  @override
  State<CommunityReelsPage> createState() => _CommunityReelsPageState();
}

class _CommunityReelsPageState extends State<CommunityReelsPage> {
  final _pages = PageController();
  bool _uploading = false;
  int _activeIndex = 0;

  Future<void> _publishClip() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _uploading) return;

    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('شنو تريد تنشر بالريلز؟')),
              ListTile(
                leading: const Icon(Icons.video_library_outlined),
                title: const Text('فيديو'),
                onTap: () => Navigator.pop(sheetContext, 'video'),
              ),
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('صورة'),
                onTap: () => Navigator.pop(sheetContext, 'image'),
              ),
              ListTile(
                leading: const Icon(Icons.gif_box_outlined),
                title: const Text('GIF متحرك'),
                onTap: () => Navigator.pop(sheetContext, 'gif'),
              ),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !mounted) return;

    XFile? file;
    try {
      if (kind == 'video') {
        file = await ImagePicker().pickVideo(
          source: ImageSource.gallery,
          maxDuration: const Duration(seconds: 120),
        );
      } else if (kind == 'image') {
        file = await ImagePicker().pickImage(source: ImageSource.gallery);
      } else {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['gif'],
          withData: false,
        );
        final path = picked?.files.single.path;
        if (path != null) {
          file = XFile(path, name: picked!.files.single.name);
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر اختيار الملف: $error')),
        );
      }
      return;
    }
    if (file == null || !mounted) return;

    final caption = TextEditingController();
    final publish = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نشر في مقاطع الملتقى'),
        content: TextField(
          controller: caption,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'اكتب وصفاً (اختياري)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('نشر'),
          ),
        ],
      ),
    );
    if (publish != true || !mounted) {
      caption.dispose();
      return;
    }

    setState(() => _uploading = true);
    try {
      // The existing Supabase policy allows member-owned media under stories/{uid}.
      final url = await uploadForumMedia(file, folder: 'stories');
      final profile = await FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(user.uid)
          .get();
      final clip = <String, dynamic>{
        'authorId': user.uid,
        'authorName': profile.data()?['name'] ?? user.displayName ?? 'عضو',
        'authorPhoto': profile.data()?['photoUrl'] ?? '',
        'caption': caption.text.trim(),
        'mediaType': kind,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (kind == 'video') {
        clip['videoUrl'] = url;
      } else {
        clip['mediaUrl'] = url;
      }
      await FirebaseFirestore.instance.collection('communityClips').add(clip);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم نشر المحتوى في مقاطع الملتقى')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر النشر: $error')),
        );
      }
    } finally {
      caption.dispose();
      if (mounted) setState(() => _uploading = false);
    }
  }
  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('مقاطع الملتقى'),
            actions: [
              IconButton(
                tooltip: 'نشر مقطع',
                onPressed: _uploading ? null : _publishClip,
                icon: _uploading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_box_outlined),
              ),
            ],
          ),
          body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('communityClips')
                .orderBy('createdAt', descending: true)
                .limit(100)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text(
                    'تعذر تحميل المقاطع. تحقق من الاتصال وقواعد Firestore.',
                    style: TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final clips = snapshot.data!.docs;
              if (clips.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.video_library_outlined,
                            color: Colors.white54, size: 64),
                        const SizedBox(height: 14),
                        const Text(
                          'مقاطع الملتقى بانتظار أول فيديو!',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _uploading ? null : _publishClip,
                          icon: const Icon(Icons.add),
                          label: const Text('انشر أول مقطع'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return PageView.builder(
                controller: _pages,
                scrollDirection: Axis.vertical,
                itemCount: clips.length,
                onPageChanged: (index) => setState(() => _activeIndex = index),
                itemBuilder: (context, index) => _CommunityReelTile(
                  key: ValueKey(clips[index].id),
                  clip: clips[index],
                  active: index == _activeIndex,
                ),
              );
            },
          ),
        ),
      );
}

class _CommunityReelTile extends StatefulWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> clip;
  final bool active;
  const _CommunityReelTile({super.key, required this.clip, required this.active});

  @override
  State<_CommunityReelTile> createState() => _CommunityReelTileState();
}

class _CommunityReelTileState extends State<_CommunityReelTile> {
  VideoPlayerController? _video;
  bool _loading = true;
  String? _videoError;
  bool _muted = false;
  bool _busy = false;
  final AudioRecorder _commentRecorder = AudioRecorder();
  bool _recordingComment = false;
  bool _viewRecorded = false;
  DateTime? _commentVoiceStarted;

  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  CollectionReference<Map<String, dynamic>> get _likes => FirebaseFirestore
      .instance
      .collection('communityClips')
      .doc(widget.clip.id)
      .collection('likes');
  CollectionReference<Map<String, dynamic>> get _comments => FirebaseFirestore
      .instance
      .collection('communityClips')
      .doc(widget.clip.id)
      .collection('comments');

  @override
  void initState() {
    super.initState();
    if (widget.active) { _initializeVideo(); _recordView(); }
  }

  @override
  void didUpdateWidget(covariant _CommunityReelTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      if (widget.active) {
        _loading = true;
        _videoError = null;
        _initializeVideo();
        _recordView();
      } else {
        _video?.pause();
        _video?.dispose();
        _video = null;
      }
    }
  }

  Future<void> _initializeVideo() async {
    final data = widget.clip.data();
    final mediaType = (data['mediaType'] ?? 'video').toString();
    if (mediaType != 'video') {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final url = (data['videoUrl'] ?? data['mediaUrl'] ?? '').toString();
    if (!url.startsWith('https://')) {
      if (mounted) setState(() {
        _loading = false;
        _videoError = 'رابط الفيديو غير موجود أو غير صالح. أعد رفع المقطع بعد تفعيل التخزين.';
      });
      return;
    }
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await controller.initialize().timeout(const Duration(seconds: 25));
      await controller.setLooping(true);
      await controller.setVolume(_muted ? 0 : 1);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _video = controller;
      setState(() => _loading = false);
      await controller.play();
    } catch (error) {
      await controller.dispose();
      if (mounted) setState(() {
        _loading = false;
        _videoError = 'تعذر تشغيل الفيديو. تحقق من رابط الملف والتخزين والاتصال.';
      });
    }
  }

  Future<void> _toggleLike() async {
    final ref = _likes.doc(_uid);
    final existing = await ref.get();
    if (existing.exists) {
      await ref.delete();
    } else {
      await ref.set({
        'uid': _uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> _recordView() async {
    if (_viewRecorded || FirebaseAuth.instance.currentUser == null) return;
    _viewRecorded = true;
    try {
      final ref = FirebaseFirestore.instance.collection('communityClips')
          .doc(widget.clip.id).collection('views').doc(_uid);
      final existing = await ref.get();
      if (!existing.exists) {
        await ref.set({'viewerId': _uid, 'createdAt': FieldValue.serverTimestamp()});
      }
    } catch (_) {
      _viewRecorded = false;
    }
  }

  Future<void> _toggleSaveClip() async {
    final ref = FirebaseFirestore.instance.collection('users').doc(_uid)
        .collection('savedClips').doc(widget.clip.id);
    final existing = await ref.get();
    if (existing.exists) {
      await ref.delete();
    } else {
      final data = widget.clip.data();
      await ref.set({
        'clipId': widget.clip.id,
        'authorId': (data['authorId'] ?? '').toString(),
        'authorName': (data['authorName'] ?? 'عضو').toString(),
        'caption': (data['caption'] ?? '').toString(),
        'videoUrl': (data['videoUrl'] ?? '').toString(),
        'savedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  Future<void> _toggleFollowCreator() async {
    final authorId = (widget.clip.data()['authorId'] ?? '').toString();
    if (authorId.isEmpty || authorId == _uid) return;
    final db = FirebaseFirestore.instance;
    final following = db.collection('publicProfiles').doc(_uid)
        .collection('following').doc(authorId);
    final follower = db.collection('publicProfiles').doc(authorId)
        .collection('followers').doc(_uid);
    final existing = await following.get();
    final batch = db.batch();
    if (existing.exists) {
      batch.delete(following);
      batch.delete(follower);
    } else {
      batch.set(following, {'userId': authorId, 'createdAt': FieldValue.serverTimestamp()});
      batch.set(follower, {'userId': _uid, 'createdAt': FieldValue.serverTimestamp()});
    }
    await batch.commit();
  }

  Future<void> _showComments() async {
    final input = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 18,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
          ),
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * .62,
            child: Column(
              children: [
                const Text('تعليقات المقطع',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Expanded(
                  child: StreamBuilder<
                      QuerySnapshot<Map<String, dynamic>>>(
                    stream: _comments
                        .orderBy('createdAt', descending: true)
                        .limit(100)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(
                            child: CircularProgressIndicator());
                      }
                      if (snapshot.data!.docs.isEmpty) {
                        return const Center(child: Text('لا توجد تعليقات بعد'));
                      }
                      return ListView(
                        children: snapshot.data!.docs.map((doc) {
                          final data = doc.data();
                          final founder = FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';
                          final mine = data['authorId'] == _uid;
                          return ListTile(
                            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                            title: Text((data['authorName'] ?? 'عضو').toString()),
                            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              if ((data['text'] ?? '').toString().isNotEmpty) Text((data['text'] ?? '').toString()),
                              if (data['mediaType'] == 'audio' && data['audioUrl'] is String)
                                _ReelCommentAudio(url: data['audioUrl'] as String),
                              if ((data['mediaType'] == 'image' || data['mediaType'] == 'gif') && data['mediaUrl'] is String)
                                Padding(padding: const EdgeInsets.only(top: 6), child: ClipRRect(borderRadius: BorderRadius.circular(10),
                                  child: Image.network(data['mediaUrl'] as String, width: 190, height: 150, fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Text('تعذر عرض المرفق')))),
                            ]),
                            trailing: PopupMenuButton<String>(
                              tooltip: 'خيارات التعليق',
                              onSelected: (action) async {
                                if (action == 'copy') {
                                  await Clipboard.setData(ClipboardData(text: (data['text'] ?? '').toString()));
                                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نسخ التعليق')));
                                } else if (action == 'delete' && (mine || founder)) {
                                  await doc.reference.delete();
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(value: 'copy', child: Text('نسخ التعليق')),
                                if (mine || founder) const PopupMenuItem(value: 'delete', child: Text('حذف التعليق')),
                              ],
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
                Row(
                  children: [
                    IconButton(tooltip: 'إرفاق صورة', onPressed: () => _sendCommentMedia(kind: 'image'),
                      icon: const Icon(Icons.image_outlined)),
                    IconButton(tooltip: 'إرفاق GIF متحرك', onPressed: () => _sendCommentMedia(kind: 'gif'),
                      icon: const Icon(Icons.gif_box_outlined)),
                    IconButton(tooltip: _recordingComment ? 'إيقاف وإرسال الفويس' : 'تسجيل فويس',
                      color: _recordingComment ? Colors.red : null, onPressed: _toggleCommentVoice,
                      icon: Icon(_recordingComment ? Icons.stop_circle : Icons.mic_none)),
                    Expanded(
                      child: TextField(
                        controller: input,
                        maxLength: 300,
                        decoration: const InputDecoration(
                          hintText: 'اكتب تعليقاً...',
                          counterText: '',
                        ),
                      ),
                    ),
                    IconButton.filled(
                      onPressed: () async {
                        final text = input.text.trim();
                        if (text.isEmpty) return;
                        final profile = await FirebaseFirestore.instance
                            .collection('publicProfiles')
                            .doc(_uid)
                            .get();
                        await _comments.add({
                          'authorId': _uid,
                          'authorName':
                              profile.data()?['name'] ?? 'عضو',
                          'text': text,
                          'createdAt': FieldValue.serverTimestamp(),
                        });
                        input.clear();
                      },
                      icon: const Icon(Icons.send),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    input.dispose();
  }

  Future<void> _shareClipPrivately() async {
    final profiles = await FirebaseFirestore.instance.collection('publicProfiles').limit(100).get();
    if (!mounted) return;
    final candidates = profiles.docs.where((p) => p.id != _uid).toList();
    final recipient = await showModalBottomSheet<QueryDocumentSnapshot<Map<String, dynamic>>>(
      context: context, isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .65,
          child: Column(children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('مشاركة المقطع برسالة خاصة',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
            Expanded(child: ListView.builder(
              itemCount: candidates.length,
              itemBuilder: (context, index) {
                final profile = candidates[index];
                final data = profile.data();
                return ListTile(
                  leading: CircleAvatar(
                    backgroundImage: (data['photoUrl'] is String && (data['photoUrl'] as String).startsWith('https://'))
                      ? NetworkImage(data['photoUrl'] as String) : null,
                    child: const Icon(Icons.person_outline)),
                  title: Text((data['name'] ?? 'عضو').toString()),
                  onTap: () => Navigator.pop(sheetContext, profile));
              })),
          ]),
        )),
      ),
    );
    if (recipient == null) return;
    final otherUid = recipient.id;
    final otherName = (recipient.data()['name'] ?? 'عضو').toString();
    final members = <String>[_uid, otherUid]..sort();
    final conversationId = members.join('_');
    final db = FirebaseFirestore.instance;
    final me = await db.collection('publicProfiles').doc(_uid).get();
    final myName = (me.data()?['name'] ?? FirebaseAuth.instance.currentUser?.displayName ?? 'عضو').toString();
    final conversation = db.collection('conversations').doc(conversationId);
    final clipData = widget.clip.data();
    final mediaType = (clipData['mediaType'] ?? 'video').toString();
    final message = <String, dynamic>{
      'text': '🎬 تمت مشاركة محتوى من مقاطع ملتقى شباب المستقبل',
      'type': mediaType == 'gif' ? 'gif' : mediaType == 'image' ? 'image' : 'video',
      'senderId': _uid,
      'senderRole': FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com' ? 'founder' : 'member',
      'senderName': myName,
      'createdAt': FieldValue.serverTimestamp(),
      'sharedClipId': widget.clip.id,
    };
    if (mediaType == 'gif') {
      message['gifUrl'] = clipData['mediaUrl'] ?? clipData['gifUrl'];
    } else if (mediaType == 'image') {
      message['imageUrl'] = clipData['mediaUrl'] ?? clipData['imageUrl'];
    } else {
      message['videoUrl'] = clipData['videoUrl'] ?? clipData['mediaUrl'];
    }
    final batch = db.batch();
    batch.set(conversation, {
      'members': members, 'memberA': members[0], 'memberB': members[1],
      'memberNames': {_uid: myName, otherUid: otherName},
      'lastMessage': '🎬 تمت مشاركة مقطع من مقاطع الملتقى',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    batch.set(conversation.collection('messages').doc(), message);
    await batch.commit();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تمت مشاركة المقطع مع $otherName')));
  }

  Future<void> _sendCommentMedia({required String kind}) async {
    try {
      XFile? file;
      if (kind == 'gif') {
        final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['gif']);
        final path = picked?.files.single.path;
        if (path != null) file = XFile(path, name: picked!.files.single.name);
      } else {
        file = await ImagePicker().pickImage(source: ImageSource.gallery);
      }
      if (file == null) return;
      final url = await uploadForumMedia(file, folder: 'stories');
      final profile = await FirebaseFirestore.instance.collection('publicProfiles').doc(_uid).get();
      await _comments.add({
        'authorId': _uid, 'authorName': profile.data()?['name'] ?? 'عضو',
        'text': '', 'mediaType': kind == 'gif' ? 'gif' : 'image',
        'mediaUrl': url, 'mediaFormat': kind == 'gif' ? 'gif' : 'image',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إرفاق الصورة: $error')));
    }
  }

  Future<void> _toggleCommentVoice() async {
    try {
      if (!_recordingComment) {
        if (!await _commentRecorder.hasPermission()) throw StateError('يلزم السماح باستخدام الميكروفون.');
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/reel_comment_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _commentRecorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100),
          path: path);
        if (mounted) setState(() { _recordingComment = true; _commentVoiceStarted = DateTime.now(); });
        return;
      }
      final path = await _commentRecorder.stop();
      final started = _commentVoiceStarted;
      if (mounted) setState(() { _recordingComment = false; _commentVoiceStarted = null; });
      if (path == null || started == null) return;
      final seconds = DateTime.now().difference(started).inSeconds.clamp(1, 180);
      final url = await uploadForumMedia(
        XFile(path, name: 'reel_comment_${DateTime.now().millisecondsSinceEpoch}.m4a'),
        folder: 'voice-messages');
      final profile = await FirebaseFirestore.instance.collection('publicProfiles').doc(_uid).get();
      await _comments.add({
        'authorId': _uid, 'authorName': profile.data()?['name'] ?? 'عضو',
        'text': '', 'mediaType': 'audio', 'audioUrl': url,
        'durationSeconds': seconds, 'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (mounted) setState(() => _recordingComment = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تسجيل التعليق الصوتي: $error')));
    }
  }

  Future<void> _reportClip() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('الإبلاغ عن المقطع'),
        children: [
          for (final item in [
            'محتوى غير مناسب',
            'تنمّر أو إساءة',
            'انتحال أو تضليل',
            'سبب آخر',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, item),
              child: Text(item),
            ),
        ],
      ),
    );
    if (reason == null) return;
    await FirebaseFirestore.instance.collection('reports').add({
      'reporterId': _uid,
      'targetId': widget.clip.id,
      'targetType': 'communityClip',
      'reason': reason,
      'status': 'new',
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال البلاغ للمراجعة')),
      );
    }
  }

  Future<void> _deleteClip() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف المقطع؟'),
        content: const Text('سيتم حذف المقطع من مقاطع الملتقى.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final data = widget.clip.data();
    final url = (data['videoUrl'] ?? '').toString();
    if (url.startsWith('https://')) {
      try {
        await deleteForumMedia(url);
      } catch (_) {}
    }
    await widget.clip.reference.delete();
  }

  @override
  void dispose() {
    _video?.dispose();
    _commentRecorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.clip.data();
    final authorId = (data['authorId'] ?? '').toString();
    final isOwner = authorId == _uid;
    final isFounder = FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        if (widget.active && _video?.value.isInitialized == true)
          Center(
            child: AspectRatio(
              aspectRatio: _video!.value.aspectRatio,
              child: VideoPlayer(_video!),
            ),
          )
        else if ((data['mediaType'] == 'image' || data['mediaType'] == 'gif')
            && ((data['mediaUrl'] ?? '').toString().startsWith('https://')))
          Center(
            child: Image.network(
              (data['mediaUrl'] ?? '').toString(),
              fit: BoxFit.contain,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.broken_image_outlined, color: Colors.white54, size: 64),
            ),
          )
        else if (_loading)
          const Center(
              child: CircularProgressIndicator(color: Colors.white))
        else if (_videoError != null && (data['mediaType'] ?? 'video') == 'video')
          Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined, color: Colors.white70, size: 52),
                  const SizedBox(height: 12),
                  Text(_videoError!, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() { _loading = true; _videoError = null; });
                      _initializeVideo();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          )
        else
          const Center(
            child: Icon(Icons.video_library_outlined,
                color: Colors.white54, size: 64),
          ),
        Positioned(
          right: 14,
          left: 14,
          bottom: 24,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Colors.black.withValues(alpha: .88),
                  Colors.transparent,
                ],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 48, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '@${data['authorName'] ?? 'عضو'}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold),
                        ),
                        if ((data['caption'] ?? '').toString().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              data['caption'].toString(),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        const SizedBox(height: 8),
                        if (!isOwner && authorId.isNotEmpty)
                          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                            stream: FirebaseFirestore.instance.collection('publicProfiles')
                                .doc(_uid).collection('following').doc(authorId).snapshots(),
                            builder: (context, snapshot) => TextButton.icon(
                              onPressed: _toggleFollowCreator,
                              style: TextButton.styleFrom(foregroundColor: Colors.white),
                              icon: Icon(snapshot.data?.exists == true ? Icons.person_remove_alt_1 : Icons.person_add_alt_1, size: 17),
                              label: Text(snapshot.data?.exists == true ? 'تتابعه' : 'متابعة'),
                            ),
                          ),
                        const Text(
                          'مقاطع دائمة لمجتمع ملتقى شباب المستقبل',
                          style:
                              TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        stream: _likes.doc(_uid).snapshots(),
                        builder: (context, snapshot) => IconButton(
                          color: Colors.white,
                          onPressed: _toggleLike,
                          icon: Icon(snapshot.data?.exists == true
                              ? Icons.favorite
                              : Icons.favorite_border),
                        ),
                      ),
                      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: _likes.snapshots(),
                        builder: (context, snapshot) => Text(
                          '${snapshot.data?.docs.length ?? 0}',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        stream: FirebaseFirestore.instance.collection('users').doc(_uid)
                            .collection('savedClips').doc(widget.clip.id).snapshots(),
                        builder: (context, snapshot) => IconButton(
                          color: Colors.white,
                          tooltip: snapshot.data?.exists == true ? 'إزالة من المحفوظات' : 'حفظ المقطع',
                          onPressed: _toggleSaveClip,
                          icon: Icon(snapshot.data?.exists == true ? Icons.bookmark : Icons.bookmark_border),
                        ),
                      ),
                      StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                        stream: FirebaseFirestore.instance.collection('communityClips')
                            .doc(widget.clip.id).collection('views').snapshots(),
                        builder: (context, snapshot) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.visibility_outlined, color: Colors.white, size: 17),
                            const SizedBox(width: 3),
                            Text('${snapshot.data?.docs.length ?? 0}', style: const TextStyle(color: Colors.white, fontSize: 12)),
                          ],
                        ),
                      ),
                      IconButton(
                        color: Colors.white,
                        onPressed: _showComments,
                        icon: const Icon(Icons.mode_comment_outlined),
                      ),
                      IconButton(
                        color: Colors.white,
                        tooltip: 'مشاركة برسالة خاصة',
                        onPressed: _shareClipPrivately,
                        icon: const Icon(Icons.send_outlined),
                      ),
                      IconButton(
                        color: Colors.white,
                        onPressed: _reportClip,
                        icon: const Icon(Icons.flag_outlined),
                      ),
                      if (isOwner || isFounder)
                        IconButton(
                          color: Colors.white,
                          onPressed: _busy
                              ? null
                              : () async {
                                  setState(() => _busy = true);
                                  try {
                                    await _deleteClip();
                                  } finally {
                                    if (mounted) setState(() => _busy = false);
                                  }
                                },
                          icon: const Icon(Icons.delete_outline),
                        ),
                      if ((data['mediaType'] ?? 'video') == 'video')
                        IconButton(
                          color: Colors.white,
                          tooltip: _muted ? 'تشغيل الصوت' : 'كتم الصوت',
                          onPressed: () async {
                            _muted = !_muted;
                            await _video?.setVolume(_muted ? 0.0 : 1.0);
                            if (mounted) setState(() {});
                          },
                          icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}


class _ReelCommentAudio extends StatefulWidget {
  final String url;
  const _ReelCommentAudio({required this.url});

  @override
  State<_ReelCommentAudio> createState() => _ReelCommentAudioState();
}

class _ReelCommentAudioState extends State<_ReelCommentAudio> {
  final AudioPlayer _player = AudioPlayer();
  bool _loading = false;

  Future<void> _toggle() async {
    try {
      if (_player.playing) {
        await _player.pause();
        return;
      }
      setState(() => _loading = true);
      if (_player.audioSource == null) await _player.setUrl(widget.url);
      await _player.play();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تشغيل التعليق الصوتي')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<PlayerState>(
    stream: _player.playerStateStream,
    builder: (context, snapshot) => TextButton.icon(
      onPressed: _loading ? null : _toggle,
      icon: _loading
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(snapshot.data?.playing == true ? Icons.pause_circle : Icons.play_circle),
      label: const Text('تعليق صوتي'),
    ),
  );
}
