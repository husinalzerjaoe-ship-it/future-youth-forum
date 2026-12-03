import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'watch_party.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:http/http.dart' as http;
import 'package:gal/gal.dart';
import 'media_upload_service.dart';
import 'v31_member_titles.dart';

const _brand = Color(0xFF6554D9);
final _db = FirebaseFirestore.instance;
String get _uid => FirebaseAuth.instance.currentUser!.uid;

String _chatId(String a, String b) => a.compareTo(b) < 0 ? '${a}_${b}' : '${b}_${a}';

List<String> _conversationMembers(Map<String, dynamic> data) {
  final raw = data['members'];
  if (raw is List) {
    final values = raw.whereType<String>().where((value) => value.isNotEmpty).toSet().toList()..sort();
    if (values.length == 2) return values;
  }
  final first = data['memberA'];
  final second = data['memberB'];
  if (first is String && second is String && first.isNotEmpty && second.isNotEmpty && first != second) {
    return <String>[first, second]..sort();
  }
  return <String>[];
}
Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _watchDirectConversations() {
  final controller = StreamController<List<QueryDocumentSnapshot<Map<String, dynamic>>>>();
  final queries = <Query<Map<String, dynamic>>>[
    _db.collection('conversations').where('memberA', isEqualTo: _uid),
    _db.collection('conversations').where('memberB', isEqualTo: _uid),
    _db.collection('conversations').where('members', arrayContains: _uid),
  ];
  const queryNames = ['memberA', 'memberB', 'members'];
  final latest = List<Map<String, QueryDocumentSnapshot<Map<String, dynamic>>>>.generate(3, (_) => {});
  final succeeded = List<bool>.filled(3, false);
  final failed = List<String?>.filled(3, null);
  final subscriptions = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  bool emittedFatalError = false;

  void publish() {
    final merged = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final group in latest) { merged.addAll(group); }
    controller.add(merged.values.toList());
  }

  controller.onListen = () {
    for (var index = 0; index < queries.length; index++) {
      final slot = index;
      subscriptions.add(queries[index].snapshots().listen((snapshot) {
        succeeded[slot] = true;
        latest[slot] = {for (final doc in snapshot.docs) doc.id: doc};
        publish();
      }, onError: (Object error, StackTrace stack) {
        failed[slot] = error.toString();
        // A legacy-schema query can be denied while another membership query
        // succeeds. Do not fail the entire inbox because one listener failed.
        if (!succeeded.any((value) => value) &&
            failed.every((value) => value != null) &&
            !emittedFatalError) {
          emittedFatalError = true;
          controller.addError(StateError(
            'All private inbox queries failed: ' +
            List.generate(3, (i) => queryNames[i] + ': ' + failed[i]!).join(' | ')
          ), stack);
        }
      }));
    }
  };
  controller.onCancel = () async {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
  };
  return controller.stream;
}


class DirectMessagesPage extends StatefulWidget {
  const DirectMessagesPage({super.key});
  @override
  State<DirectMessagesPage> createState() => _DirectMessagesPageState();
}

class _DirectMessagesPageState extends State<DirectMessagesPage> {
  final searchController = TextEditingController();
  String query = '';

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  String _timeLabel(dynamic value) {
    if (value is! Timestamp) return 'محادثة';
    final diff = DateTime.now().difference(value.toDate());
    if (diff.inMinutes < 1) return 'الآن';
    if (diff.inHours < 1) return 'قبل ${diff.inMinutes} د';
    if (diff.inDays < 1) return 'قبل ${diff.inHours} س';
    if (diff.inDays < 7) return 'قبل ${diff.inDays} ي';
    final date = value.toDate();
    return '${date.day}/${date.month}';
  }

  Future<void> _showConversationOptions(DocumentSnapshot<Map<String, dynamic>> doc) async {
    final data = doc.data() ?? {};
    final pinned = (data['pinnedBy'] is List) && List<String>.from(data['pinnedBy']).contains(_uid);
    final muted = (data['mutedBy'] is List) && List<String>.from(data['mutedBy']).contains(_uid);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
            title: Text(pinned ? 'إلغاء تثبيت المحادثة' : 'تثبيت المحادثة بالأعلى'),
            onTap: () => Navigator.pop(sheet, 'pin'),
          ),
          ListTile(
            leading: Icon(muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
            title: Text(muted ? 'تشغيل إشعارات المحادثة' : 'كتم إشعارات المحادثة'),
            onTap: () => Navigator.pop(sheet, 'mute'),
          ),
        ])),
      ),
    );
    if (action == null) return;
    final field = action == 'pin' ? 'pinnedBy' : 'mutedBy';
    final wasEnabled = action == 'pin' ? pinned : muted;
    try {
      await doc.reference.update({
        field: wasEnabled ? FieldValue.arrayRemove([_uid]) : FieldValue.arrayUnion([_uid]),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(action == 'pin'
              ? (wasEnabled ? 'تم إلغاء تثبيت المحادثة' : 'تم تثبيت المحادثة بالأعلى')
              : (wasEnabled ? 'تم تشغيل الإشعارات' : 'تم كتم إشعارات المحادثة')),
        ));
      }
    } on FirebaseException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحديث المحادثة: ${e.code}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الرسائل الخاصة'),
        actions: [
          IconButton(
            tooltip: 'تحديث القائمة',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _brand, foregroundColor: Colors.white,
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StartDirectMessagePage())),
        icon: const Icon(Icons.edit), label: const Text('محادثة جديدة'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: TextField(
            controller: searchController,
            onChanged: (value) => setState(() => query = value.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'ابحث باسم العضو أو نص آخر رسالة',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty ? null : IconButton(
                tooltip: 'مسح البحث',
                icon: const Icon(Icons.close_rounded),
                onPressed: () { searchController.clear(); setState(() => query = ''); },
              ),
              filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(child: StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
          stream: _watchDirectConversations(),
          builder: (context, s) {
            if (s.hasError) {
              final error = s.error;
              final code = error is FirebaseException ? error.code : 'unknown';
              return Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.mark_email_unread_outlined, size: 42),
                  const SizedBox(height: 10),
                  const Text('تعذر تحميل الرسائل الخاصة'),
                  const SizedBox(height: 6),
                  Text('رمز الخطأ: $code', style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                  const SizedBox(height: 8),
                  const Text('تحقق من الاتصال وصلاحيات Firestore ثم اضغط تحديث.', textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(onPressed: () => setState(() {}),
                    icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                ]),
              ));
            }
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final conversations = [...s.data!]..sort((a, b) {
              final ap = (a.data()['pinnedBy'] is List) && List<String>.from(a.data()['pinnedBy']).contains(_uid);
              final bp = (b.data()['pinnedBy'] is List) && List<String>.from(b.data()['pinnedBy']).contains(_uid);
              if (ap != bp) return ap ? -1 : 1;
              final av = a.data()['updatedAt'] ?? a.data()['lastMessageAt'];
              final bv = b.data()['updatedAt'] ?? b.data()['lastMessageAt'];
              final at = av is Timestamp ? av : Timestamp(0, 0);
              final bt = bv is Timestamp ? bv : Timestamp(0, 0);
              return bt.compareTo(at);
            });
            final visible = conversations.where((doc) {
              final data = doc.data();
              final members = _conversationMembers(data);
              final other = members.firstWhere((x) => x != _uid, orElse: () => '');
              final names = Map<String, dynamic>.from(data['memberNames'] ?? {});
              final name = (names[other] ?? 'عضو').toString().toLowerCase();
              final last = (data['lastMessage'] ?? '').toString().toLowerCase();
              return query.isEmpty || name.contains(query) || last.contains(query);
            }).toList();
            if (conversations.isEmpty) {
              return Center(child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.forum_outlined, size: 54, color: Colors.white38),
                  const SizedBox(height: 12),
                  const Text('ما عندك محادثات بعد', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('ابدأ محادثة جديدة، وراح تظهر هنا تلقائياً عند إنشاء الرسائل.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StartDirectMessagePage())),
                    icon: const Icon(Icons.person_add_alt_1), label: const Text('اختيار عضو'),
                  ),
                ]),
              ));
            }
            if (visible.isEmpty) return const Center(child: Text('ما لقينا محادثات تطابق بحثك.'));
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 90),
              itemCount: visible.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, index) {
                final doc = visible[index];
                final d = doc.data();
                final members = _conversationMembers(d);
                final other = members.firstWhere((x) => x != _uid, orElse: () => '');
                final names = Map<String, dynamic>.from(d['memberNames'] ?? {});
                final name = names[other] as String? ?? 'عضو';
                final last = d['lastMessage'] as String? ?? 'ابدأ المحادثة';
                final time = _timeLabel(d['updatedAt'] ?? d['lastMessageAt']);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  leading: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: _db.collection('publicProfiles').doc(other).snapshots(),
                    builder: (context, profile) {
                      final photo = profile.data?.data()?['photoUrl'] as String?;
                      return CircleAvatar(
                        radius: 25,
                        backgroundImage: photo != null && photo.startsWith('https://') ? NetworkImage(photo) : null,
                        child: photo == null || !photo.startsWith('https://') ? Text(name.isNotEmpty ? name.characters.first : '؟') : null,
                      );
                    },
                  ),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(last, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(time, style: const TextStyle(fontSize: 10, color: Colors.white54)),
                    const SizedBox(height: 4),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if ((d['pinnedBy'] is List) && List<String>.from(d['pinnedBy']).contains(_uid))
                        const Icon(Icons.push_pin_rounded, size: 15, color: Color(0xFFFFC857)),
                      if ((d['mutedBy'] is List) && List<String>.from(d['mutedBy']).contains(_uid))
                        const Icon(Icons.notifications_off_outlined, size: 15, color: Colors.white54),
                      const Icon(Icons.chevron_left, size: 18, color: Colors.white38),
                    ]),
                  ]),
                  onLongPress: () => _showConversationOptions(doc),
                  onTap: () async {
                    if (members.length != 2 || !members.contains(_uid)) return;
                    try {
                      if (doc.data()['members'] is! List) {
                        await doc.reference.set({'members': members}, SetOptions(merge: true));
                      }
                      if (!context.mounted) return;
                      Navigator.push(context, MaterialPageRoute(builder: (_) => DirectChatPage(conversationId: doc.id, otherUid: other, otherName: name)));
                    } on FirebaseException catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر استعادة المحادثة القديمة: ${e.code}')));
                    }
                  },
                );
              },
            );
          },
        )),
      ]),
    ),
  );
}

class StartDirectMessagePage extends StatefulWidget {
  const StartDirectMessagePage({super.key});
  @override State<StartDirectMessagePage> createState() => _StartDirectMessagePageState();
}
class _StartDirectMessagePageState extends State<StartDirectMessagePage> {
  String query = '';
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('اختيار عضو')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث عن عضو بالاسم', border: OutlineInputBorder()),
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
        )),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _db.collection('publicProfiles').orderBy('name').limit(200).snapshots(),
          builder: (context, s) {
            if (s.hasError) return const Center(child: Text('تعذر البحث عن الأعضاء'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final docs = s.data!.docs.where((d) => d.id != _uid && ((d.data()['name'] as String? ?? '').toLowerCase().contains(query))).toList();
            if (docs.isEmpty) return const Center(child: Text('ما لقينا أعضاء بهذا الاسم'));
            return ListView(children: docs.map((d) {
              final name = d.data()['name'] as String? ?? 'عضو';
              return ListTile(
                leading: CircleAvatar(
                  backgroundImage: (d.data()['photoUrl'] as String?)?.startsWith('https://') == true
                      ? NetworkImage(d.data()['photoUrl'] as String) : null,
                  child: (d.data()['photoUrl'] as String?)?.startsWith('https://') == true
                      ? null : Text(name.isNotEmpty ? name.characters.first : '؟'),
                ),
                title: Text(name),
                subtitle: const Text('ابدأ محادثة خاصة'),
                onTap: () async {
                  final id = _chatId(_uid, d.id);
                  final me = FirebaseAuth.instance.currentUser!;
                  final myProfile = await _db.collection('publicProfiles').doc(_uid).get();
                  try {
                    final controls = (await _db.collection('chatControls').doc('main').get()).data() ?? {};
                    if (controls['directMessagesEnabled'] == false) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('المحادثات الخاصة متوقفة مؤقتاً من الإدارة.')));
                      return;
                    }
                    final conversation = _db.collection('conversations').doc(id);
                    // Avoid reading a missing conversation: Firestore denies get()
                    // on a non-existent private chat, preventing first-time DMs.
                    // A stable participant order keeps the same two-member room ID.
                    final members = <String>[_uid, d.id]..sort();
                    await conversation.set({
                      'members': members,
                      'memberA': members[0],
                      'memberB': members[1],
                      'memberNames': {
                        _uid: myProfile.data()?['name'] ?? me.displayName ?? 'عضو',
                        d.id: name,
                      },
                      'updatedAt': FieldValue.serverTimestamp(),
                    }, SetOptions(merge: true));
                    if (!context.mounted) return;
                    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => DirectChatPage(conversationId: id, otherUid: d.id, otherName: name)));
                  } on FirebaseException catch (e) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر فتح المحادثة: ${e.code}')));
                  }
                },
              );
            }).toList());
          },
        )),
      ]),
    ),
  );
}

class DirectChatPage extends StatefulWidget {
  final String conversationId, otherUid, otherName;
  const DirectChatPage({super.key, required this.conversationId, required this.otherUid, required this.otherName});
  @override State<DirectChatPage> createState() => _DirectChatPageState();
}
class _DirectChatPageState extends State<DirectChatPage> {
  final controller = TextEditingController();
  bool busy = false;
  bool changingBackground = false;
  bool recordingVoice = false;
  DateTime? voiceStartedAt;
  Map<String, dynamic>? replyTo;
  final AudioRecorder voiceRecorder = AudioRecorder();
  String? backgroundUrl;
  String searchQuery = '';
  Timer? _typingTimer;
  bool _typingState = false;
  String? _lastMarkedMessageId;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _messageReadSubscription;

  @override void initState() {
    super.initState();
    _loadBackground();
    _watchIncomingMessages();
  }

  DocumentReference<Map<String, dynamic>> get _typingRef => _db
      .collection('conversations').doc(widget.conversationId)
      .collection('typing').doc(_uid);

  Future<void> _setTyping(bool value) async {
    if (_typingState == value) return;
    _typingState = value;
    try {
      if (value) {
        await _typingRef.set({
          'uid': _uid,
          'typing': true,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } else {
        await _typingRef.delete();
      }
    } catch (_) {}
  }

  void _handleTyping(String value) {
    _typingTimer?.cancel();
    if (value.trim().isEmpty) {
      unawaited(_setTyping(false));
      return;
    }
    unawaited(_setTyping(true));
    _typingTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_setTyping(false));
    });
  }

  void _watchIncomingMessages() {
    _messageReadSubscription = _db
        .collection('conversations').doc(widget.conversationId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(1)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.docs.isEmpty) return;
      final latest = snapshot.docs.first;
      if (latest.data()['senderId'] == _uid || latest.id == _lastMarkedMessageId) return;
      _lastMarkedMessageId = latest.id;
      unawaited(_markRead(latest.id));
    });
  }

  Future<void> _markRead(String messageId) async {
    try {
      await _db.collection('conversations').doc(widget.conversationId)
          .collection('readReceipts').doc(_uid).set({
        'uid': _uid,
        'lastReadMessageId': messageId,
        'lastReadAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }
  Future<void> _loadBackground() async {
    try {
      final snap = await _db.collection('conversations').doc(widget.conversationId).get();
      final map = Map<String, dynamic>.from(snap.data()?['backgrounds'] ?? {});
      if (mounted && map[_uid] is String) setState(() => backgroundUrl = map[_uid] as String);
    } catch (_) {}
  }
  Future<void> _chooseBackground() async {
    final choice = await showModalBottomSheet<String>(context: context, showDragHandle: true,
      builder: (c) => Directionality(textDirection: TextDirection.rtl, child: SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('اختر خلفية المحادثة')),
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('صورة من جهازي'), onTap: () => Navigator.pop(c, 'device')),
        ListTile(leading: const Icon(Icons.nightlight_round), title: const Text('ليل بنفسجي'), onTap: () => Navigator.pop(c, 'preset:violet')),
        ListTile(leading: const Icon(Icons.landscape_outlined), title: const Text('سماء الأنمي'), onTap: () => Navigator.pop(c, 'preset:sky')),
        ListTile(leading: const Icon(Icons.brightness_4_outlined), title: const Text('قمر ساكورا'), onTap: () => Navigator.pop(c, 'preset:sakura')),
        ListTile(leading: const Icon(Icons.restart_alt), title: const Text('إزالة الخلفية'), onTap: () => Navigator.pop(c, 'clear')),
      ]))));
    if (choice == null || !mounted) return;
    if (choice == 'clear') {
      await _db.collection('conversations').doc(widget.conversationId).set({'backgrounds': {_uid: FieldValue.delete()}}, SetOptions(merge: true));
      if (mounted) setState(() => backgroundUrl = null);
      return;
    }
    if (choice.startsWith('preset:')) {
      const presets = {
        'preset:violet': 'https://images.unsplash.com/photo-1519608487953-e999c86e7455?w=1200',
        'preset:sky': 'https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?w=1200',
        'preset:sakura': 'https://images.unsplash.com/photo-1490750967868-88aa4486c946?w=1200',
      };
      final url = presets[choice]!;
      await _db.collection('conversations').doc(widget.conversationId).set({'backgrounds': {_uid: url}}, SetOptions(merge: true));
      if (mounted) setState(() => backgroundUrl = url);
      return;
    }
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1600);
    if (picked == null || !mounted) return;
    setState(() => changingBackground = true);
    try {
      final url = await uploadForumMedia(picked, folder: 'chat-backgrounds');
      await _db.collection('conversations').doc(widget.conversationId).set({
        'backgrounds': {_uid: url},
      }, SetOptions(merge: true));
      if (mounted) setState(() => backgroundUrl = url);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تغيير الخلفية. تحقق من صلاحيات تخزين Supabase.')));
    } finally { if (mounted) setState(() => changingBackground = false); }
  }
  @override void dispose() {
    _typingTimer?.cancel();
    unawaited(_setTyping(false));
    _messageReadSubscription?.cancel();
    controller.dispose();
    voiceRecorder.dispose();
    super.dispose();
  }
  Future<void> send({String? imageUrl, String? audioUrl, String? videoUrl, String? gifUrl, String? sticker, int? durationSeconds}) async {
    final value = (sticker ?? controller.text).trim();
    if ((value.isEmpty && imageUrl == null && audioUrl == null && videoUrl == null && gifUrl == null) || busy) return;
    setState(() => busy = true);
    try {
      final controls = (await _db.collection('chatControls').doc('main').get()).data() ?? {};
      if (controls['directMessagesEnabled'] == false) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('المحادثات الخاصة متوقفة مؤقتاً من الإدارة.')));
        return;
      }
      final hasMedia = imageUrl != null || audioUrl != null || videoUrl != null || gifUrl != null;
      if (hasMedia && controls['allowMedia'] == false) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('إرسال الوسائط متوقف حالياً من الإدارة.')));
        return;
      }
      if (controls['allowLinks'] == false && RegExp(r'https?://', caseSensitive: false).hasMatch(value)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نشر الروابط متوقف حالياً من الإدارة.')));
        return;
      }
      // Users may read only their own block records. Firestore rules independently check both directions before accepting a message.
      final myBlock = await _db.collection('userBlocks').doc('${_uid}_${widget.otherUid}').get();
      if (myBlock.exists) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يمكن إرسال الرسائل: يوجد حظر بين الحسابين.')));
        return;
      }
      final sanction = (await _db.collection('userSanctions').doc(_uid).get()).data() ?? {};
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final muteUntil = sanction['muteUntil'] is Timestamp ? (sanction['muteUntil'] as Timestamp).millisecondsSinceEpoch : 0;
      final banUntil = sanction['banUntil'] is Timestamp ? (sanction['banUntil'] as Timestamp).millisecondsSinceEpoch : 0;
      if (sanction['permanentBan'] == true || banUntil > nowMs || sanction['permanentMute'] == true || muteUntil > nowMs) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا يمكنك إرسال الرسائل حالياً بسبب إجراء إداري على حسابك.')));
        return;
      }
      final profile = await _db.collection('publicProfiles').doc(_uid).get();
      final name = profile.data()?['name'] ?? FirebaseAuth.instance.currentUser?.displayName ?? 'عضو';
      final batch = _db.batch();
      final convo = _db.collection('conversations').doc(widget.conversationId);
      final msg = convo.collection('messages').doc();
      batch.set(msg, {'senderId': _uid, 'senderName': name, 'senderRole': FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com' ? 'founder' : 'member', 'text': value, 'type': sticker != null ? 'sticker' : gifUrl != null ? 'gif' : audioUrl != null ? 'voice' : videoUrl != null ? 'video' : imageUrl != null ? 'image' : 'text', if (imageUrl != null) 'imageUrl': imageUrl, if (gifUrl != null) 'gifUrl': gifUrl, if (audioUrl != null) 'audioUrl': audioUrl, if (videoUrl != null) 'videoUrl': videoUrl, if (durationSeconds != null) 'durationSeconds': durationSeconds, if (replyTo != null) 'replyToMessageId': replyTo!['id'], if (replyTo != null) 'replyToSenderName': replyTo!['senderName'], if (replyTo != null) 'replyToText': replyTo!['preview'], 'createdAt': FieldValue.serverTimestamp()});
      batch.set(convo, {'lastMessage': sticker != null ? '✨ ملصق' : gifUrl != null ? 'GIF متحرك' : audioUrl != null ? '🎙️ رسالة صوتية' : videoUrl != null ? '🎬 فيديو' : imageUrl != null ? '📷 صورة' : value, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      await batch.commit();
      controller.clear();
      _typingTimer?.cancel();
      unawaited(_setTyping(false));
      if (mounted) setState(() => replyTo = null);
      try {
        final latestConversation = (await convo.get()).data() ?? {};
        final mutedBy = latestConversation['mutedBy'] is List
            ? List<String>.from(latestConversation['mutedBy'])
            : <String>[];
        if (mutedBy.contains(widget.otherUid)) return;
        await _db.collection('notifications').add({
          'recipientId': widget.otherUid, 'actorId': _uid, 'actorName': name,
          'type': 'message', 'text': sticker != null ? 'أرسل لك ملصقاً' : gifUrl != null ? 'أرسل لك GIF متحركاً' : audioUrl != null ? 'أرسل لك رسالة صوتية' : videoUrl != null ? 'أرسل لك فيديو' : imageUrl != null ? 'أرسل لك صورة' : 'أرسل لك رسالة خاصة',
          'read': false, 'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    } on FirebaseException catch (e) {
      if (mounted) {
        final message = e.code == 'permission-denied'
            ? 'تعذر الإرسال: قد يكون أحدكما حظر الآخر أو أن صلاحية المحادثة غير متاحة.'
            : 'تعذر إرسال الرسالة (' + e.code + '). تحقق من الاتصال وحاول مجدداً.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر إرسال الرسالة. افحص اتصال الإنترنت وصلاحيات المحادثة.')));
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> handleKeyboardMedia(KeyboardInsertedContent content) async {
    final bytes = content.data;
    if (bytes == null || bytes.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لوحة المفاتيح لم توفر بيانات الملصق؛ استخدم زر GIF داخل التطبيق')));
      return;
    }
    final ext = content.mimeType == 'image/gif' ? 'gif'
        : content.mimeType == 'image/webp' ? 'webp'
        : content.mimeType == 'image/png' ? 'png' : 'jpg';
    try {
      if (mounted) setState(() => busy = true);
      final dir = await Directory.systemTemp.createTemp('forum_keyboard_media_');
      final file = File('${dir.path}/keyboard_sticker.$ext');
      await file.writeAsBytes(bytes, flush: true);
      final url = await uploadForumMedia(XFile(file.path, name: 'keyboard_sticker.$ext'), folder: 'private-chat');
      if (ext == 'gif') {
        if (mounted) setState(() => busy = false);
        await send(gifUrl: url);
      } else {
        if (mounted) setState(() => busy = false);
        await send(imageUrl: url);
      }
      try { await file.delete(); await dir.delete(); } catch (_) {}
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر إرسال ملصق لوحة المفاتيح: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> sendGif() async {
    if (busy) return;
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['gif'], allowMultiple: false, withData: false);
      final file = picked?.files.single;
      final path = file?.path;
      if (file == null || path == null || !mounted) return;
      if (file.size > 15 * 1024 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('حجم GIF يجب ألا يتجاوز 15 ميغابايت')));
        return;
      }
      setState(() => busy = true);
      final url = await uploadForumMedia(XFile(path, name: file.name), folder: 'private-chat');
      if (mounted) setState(() => busy = false);
      await send(gifUrl: url);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر إرسال GIF: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> showStickerPacks() async {
    const packs = <String, List<String>>{
      'ضحك وميمز': ['😂','🤣','😹','😆','🙃','🤪','😜','🤭','😎','🤓','🥸','😏','😅','😄','😁','😃','😆','😝','🫠','😬','😳','😱','🤯','😴','🥱','🤔','🙄','😤','🤫','🫣'],
      'حب ومشاعر': ['❤️','🩷','🧡','💛','💚','💙','💜','🖤','🤍','🤎','💖','💗','💓','💞','💕','💘','💝','💟','❣️','🌹','🌷','🌸','💐','🫶','🥰','😍','😘','💋','💌','💍'],
      'ردود وتفاعل': ['👍','👎','👏','🙌','🤝','🙏','👌','✌️','🤟','🫡','💯','🔥','⭐','🌟','✨','🎉','🎊','🏆','🥇','✅','❌','👀','💪','🫰','👋','🖐️','🤌','🫂','💡','📌'],
      'لطافة وحيوانات': ['🥹','😍','🥰','😘','🫶','🐱','🐼','🐻','🌸','🌹','✨','⭐','🐶','🐨','🦊','🐸','🐵','🐰','🐹','🐣','🦄','🐧','🦋','🐢','🐬','🦁','🐯','🐮','🐷','🐙'],
      'رياضة وألعاب': ['⚽','🏆','🎮','🎯','🎲','🏀','🎉','🚀','👑','💎','🎵','🎧','🏐','🕹️','♟️','🏓','🎤','🎬','🎨','🌙','☀️','⚡','🛸','🏁','🎸','🥁','🎹','🧩','🪄','📚'],
    };
    final chosen = await showModalBottomSheet<String>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheet) => Directionality(textDirection: TextDirection.rtl, child: SafeArea(
        child: SizedBox(height: MediaQuery.of(sheet).size.height * .58,
          child: DefaultTabController(length: packs.length, child: Column(children: [
            const Padding(padding: EdgeInsets.all(12), child: Text('حزم الملصقات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            TabBar(isScrollable: true, tabs: packs.keys.map((name) => Tab(text: name)).toList()),
            Expanded(child: TabBarView(children: packs.values.map((items) => GridView.count(
              crossAxisCount: 4, children: items.map((item) => InkWell(
                onTap: () => Navigator.pop(sheet, item),
                child: Center(child: Text(item, style: const TextStyle(fontSize: 36))),
              )).toList(),
            )).toList())),
          ])),
        ),
      )),
    );
    if (chosen != null) await send(sticker: chosen);
  }

  Future<void> sendImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (picked == null || !mounted) return;
    setState(() => busy = true);
    try {
      final url = await uploadForumMedia(picked, folder: 'private-chat');
      if (mounted) setState(() => busy = false);
      await send(imageUrl: url);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر رفع الصورة: $e')));
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> sendVideo() async {
    if (busy) return;
    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 3));
    if (picked == null || !mounted) return;
    setState(() => busy = true);
    try {
      final url = await uploadForumMedia(picked, folder: 'private-chat');
      if (!mounted) return;
      setState(() => busy = false);
      await send(videoUrl: url);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر رفع الفيديو: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> toggleVoiceRecording() async {
    if (busy) return;
    if (!recordingVoice) {
      try {
        if (!await voiceRecorder.hasPermission()) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اسمح للتطبيق باستخدام المايكروفون أولاً.')));
          return;
        }
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/private_voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
        await voiceRecorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100), path: path);
        if (mounted) setState(() { recordingVoice = true; voiceStartedAt = DateTime.now(); });
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر بدء التسجيل: $e')));
      }
      return;
    }
    try {
      final started = voiceStartedAt;
      final path = await voiceRecorder.stop();
      if (mounted) setState(() { recordingVoice = false; voiceStartedAt = null; });
      if (path == null || started == null) return;
      final elapsed = DateTime.now().difference(started).inSeconds;
      final seconds = elapsed.clamp(1, 180).toInt();
      if (elapsed > 180 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديد الرسالة الصوتية بثلاث دقائق.')));
      }
      if (mounted) setState(() => busy = true);
      final url = await uploadForumMedia(XFile(path), folder: 'private-chat');
      if (mounted) setState(() => busy = false);
      await send(audioUrl: url, durationSeconds: seconds);
    } catch (e) {
      if (mounted) {
        setState(() { recordingVoice = false; voiceStartedAt = null; });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر إرسال التسجيل الصوتي: $e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reactToMessage(String messageId, String emoji) async {
    final ref = _db.collection('conversations').doc(widget.conversationId).collection('messages').doc(messageId).collection('reactions').doc(_uid);
    final old = await ref.get();
    if (old.data()?['emoji'] == emoji) { await ref.delete(); }
    else { await ref.set({'uid': _uid, 'emoji': emoji, 'updatedAt': FieldValue.serverTimestamp()}); }
  }
  Future<void> showMessageActions(DocumentSnapshot<Map<String,dynamic>> doc) async {
    final choice = await showModalBottomSheet<String>(context: context, showDragHandle: true,
      builder: (c) => Directionality(textDirection: TextDirection.rtl, child: Wrap(children: [
        ListTile(leading: const Icon(Icons.reply, color: _brand), title: const Text('الرد على هذه الرسالة'), onTap: () => Navigator.pop(c, 'reply')),
        if (doc.data()?['senderId'] == _uid && (doc.data()?['type'] ?? 'text') == 'text')
          ListTile(leading: const Icon(Icons.edit_outlined, color: _brand), title: const Text('تعديل الرسالة'), onTap: () => Navigator.pop(c, 'edit')),
        ListTile(
          leading: Icon(doc.data()?['isPinned'] == true ? Icons.push_pin_outlined : Icons.push_pin, color: _brand),
          title: Text(doc.data()?['isPinned'] == true ? 'إلغاء تثبيت الرسالة' : 'تثبيت الرسالة'),
          onTap: () => Navigator.pop(c, 'pin'),
        ),
        if (doc.data()?['senderId'] == _uid)
          ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red), title: const Text('حذف الرسالة من الطرفين'), onTap: () => Navigator.pop(c, 'delete')),
        const ListTile(title: Text('تفاعل مع الرسالة')),
        ...['❤️','😂','🔥','👏','😍','😢'].map((e) => ListTile(leading: Text(e, style: const TextStyle(fontSize: 25)), title: Text(e), onTap: () => Navigator.pop(c, e))),
      ])));
    if (choice == 'reply') {
      final d = doc.data();
      if (d == null) return;
      final type = d['type'];
      final preview = (d['text'] as String?)?.trim().isNotEmpty == true ? (d['text'] as String).trim() : type == 'image' ? '📷 صورة' : type == 'voice' ? '🎙️ رسالة صوتية' : 'رسالة';
      if (mounted) setState(() => replyTo = {'id': doc.id, 'senderName': d['senderName'] ?? 'عضو', 'preview': preview});
    } else if (choice == 'edit') {
      final original = (doc.data()?['text'] ?? '').toString();
      final editController = TextEditingController(text: original);
      final edited = await showDialog<String>(context: context, builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعديل الرسالة'),
          content: TextField(controller: editController, autofocus: true, minLines: 1, maxLines: 5, maxLength: 1000),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(c, editController.text.trim()), child: const Text('حفظ')),
          ],
        ),
      ));
      editController.dispose();
      if (edited != null && edited.isNotEmpty && edited != original.trim()) {
        await doc.reference.update({'text': edited, 'edited': true, 'editedAt': FieldValue.serverTimestamp()});
      }
    } else if (choice == 'pin') {
      final currentlyPinned = doc.data()?['isPinned'] == true;
      await doc.reference.update({
        'isPinned': !currentlyPinned,
        if (currentlyPinned) 'pinnedBy': FieldValue.delete() else 'pinnedBy': _uid,
        if (currentlyPinned) 'pinnedAt': FieldValue.delete() else 'pinnedAt': FieldValue.serverTimestamp(),
      });
    } else if (choice == 'delete') {
      final d = doc.data() ?? {};
      final mediaUrl = (d['audioUrl'] ?? d['imageUrl'] ?? d['videoUrl'] ?? d['gifUrl']) as String?;
      if (mediaUrl != null) { try { await deleteForumMedia(mediaUrl); } catch (_) {} }
      await doc.reference.delete();
    } else if (choice != null) {
      await reactToMessage(doc.id, choice);
    }
  }
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: Row(children: [
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: _db.collection('publicProfiles').doc(widget.otherUid).snapshots(),
            builder: (context, profile) {
              final photo = profile.data?.data()?['photoUrl'] as String?;
              return CircleAvatar(
                radius: 18,
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                backgroundImage: photo != null && photo.startsWith('https://') ? NetworkImage(photo) : null,
                child: photo == null || !photo.startsWith('https://')
                    ? Text(widget.otherName.isNotEmpty ? widget.otherName.characters.first : '؟',
                        style: TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer, fontWeight: FontWeight.bold))
                    : null,
              );
            },
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.otherName),
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _db.collection('conversations').doc(widget.conversationId)
                    .collection('typing').doc(widget.otherUid).snapshots(),
                builder: (context, typing) {
                  final data = typing.data?.data() ?? {};
                  final active = data['typing'] == true;
                  return Text(
                    active ? 'يكتب الآن...' : 'محادثة خاصة',
                    style: TextStyle(fontSize: 10, color: active ? _brand : Colors.white60),
                  );
                },
              ),
            ],
          )),
        ]),
        actions: [
          IconButton(
            tooltip: 'خلفية المحادثة',
            icon: changingBackground ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.wallpaper_outlined),
            onPressed: changingBackground ? null : _chooseBackground,
          ),
          IconButton(
            tooltip: 'معلومات المحادثة',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('محادثة خاصة'),
                content: Text('محادثتك مع ${widget.otherName} خاصة بينكما. يمكنك استخدام الحظر والإبلاغ من ملف العضو.'),
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('حسناً'))],
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(
          image: backgroundUrl != null
              ? DecorationImage(image: NetworkImage(backgroundUrl!), fit: BoxFit.cover, colorFilter: ColorFilter.mode(Colors.white.withValues(alpha: .18), BlendMode.lighten))
              : null,
          gradient: backgroundUrl == null ? const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xFFF4F0FF), Color(0xFFEAF5FF), Color(0xFFFFF0F7)],
          ) : null,
        ),
        child: Stack(children: [
          Positioned(top: 22, right: 18, child: Icon(Icons.auto_awesome, color: _brand.withValues(alpha: .10), size: 54)),
          Positioned(bottom: 90, left: 16, child: Icon(Icons.star_rounded, color: Colors.pink.withValues(alpha: .10), size: 68)),
          Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: TextField(
            onChanged: (value) => setState(() => searchQuery = value.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'ابحث في هذه المحادثة...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: searchQuery.isEmpty ? null : IconButton(
                onPressed: () => setState(() => searchQuery = ''),
                icon: const Icon(Icons.close_rounded),
              ),
              filled: true,
              fillColor: Colors.white.withValues(alpha: .9),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _db.collection('conversations').doc(widget.conversationId).collection('messages').orderBy('createdAt', descending: true).limit(300).snapshots(),
          builder: (context, s) {
            if (s.hasError) return const Center(child: Text('تعذر تحميل المحادثة'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            final visible = s.data!.docs.where((doc) {
              if (searchQuery.isEmpty) return true;
              final d = doc.data();
              final haystack = '${d['text'] ?? ''} ${d['senderName'] ?? ''}'.toLowerCase();
              return haystack.contains(searchQuery);
            }).toList();
            String? latestOwnMessageId;
            for (final message in visible) {
              if (message.data()['senderId'] == _uid) {
                latestOwnMessageId = message.id;
                break;
              }
            }
            if (visible.isEmpty) return Center(child: Text(searchQuery.isEmpty ? 'ابدأ محادثتك الآن ✨' : 'ماكو رسائل تطابق البحث'));
            return ListView(padding: const EdgeInsets.all(12), children: visible.reversed.map((doc) {
              final d = doc.data(); final mine = d['senderId'] == _uid;
              return GestureDetector(onLongPress: () => showMessageActions(doc), child: Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4), padding: const EdgeInsets.all(12),
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .78),
                decoration: BoxDecoration(color: mine ? const Color(0xFFE8E2FF) : Colors.white, border: Border.all(color: const Color(0xFFB9B9C8)), borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 5, offset: Offset(0, 2))]),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if ((d['senderId'] as String? ?? '').isNotEmpty)
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _db.collection('publicProfiles').doc(d['senderId'] as String).snapshots(),
                      builder: (context, profile) {
                        final p = profile.data?.data() ?? {};
                        final senderId = d['senderId'] as String;
                        final name = p['name'] as String? ?? d['senderName'] as String? ?? 'عضو';
                        final photo = p['photoUrl'] as String?;
                        final customTitle = (p['customTitle'] ?? '').toString().trim();
                        final customTitleColor = p['customTitleColor'] is int ? p['customTitleColor'] as int : null;
                        return InkWell(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _MemberMiniProfilePage(uid: senderId, fallbackName: name))),
                          child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(mainAxisSize: MainAxisSize.min, children: [
                            CircleAvatar(radius: 13, backgroundImage: photo != null && photo.startsWith('https://') ? NetworkImage(photo) : null,
                              child: photo == null || !photo.startsWith('https://') ? const Icon(Icons.person, size: 15) : null),
                            const SizedBox(width: 6),
                            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name, style: const TextStyle(color: _brand, fontWeight: FontWeight.bold, fontSize: 12)),
                              if (customTitle.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: MemberTitleBadge(title: customTitle, colorValue: customTitleColor, compact: true)),
                            ]),
                            if (d['senderRole'] == 'founder') ...[
                              const SizedBox(width: 5),
                              const Icon(Icons.workspace_premium, size: 15, color: Color(0xFFFFB52E)),
                              const Text('المؤسس', style: TextStyle(fontSize: 10, color: Color(0xFFB77900), fontWeight: FontWeight.bold)),
                            ],
                          ])),
                        );
                      },
                    ),
                  if (d['edited'] == true)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 5),
                      child: Text('تم التعديل', style: TextStyle(fontSize: 10, color: Colors.black54, fontStyle: FontStyle.italic)),
                    ),
                  if (d['isPinned'] == true)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.push_pin_rounded, size: 13, color: _brand),
                        SizedBox(width: 4),
                        Text('رسالة مثبتة', style: TextStyle(fontSize: 10, color: _brand, fontWeight: FontWeight.bold)),
                      ]),
                    ),
                  if (d['replyToMessageId'] is String)
                    Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: _brand.withValues(alpha: .09), borderRadius: BorderRadius.circular(8), border: const Border(right: BorderSide(color: _brand, width: 3))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('رد على ${d['replyToSenderName'] ?? 'عضو'}', style: const TextStyle(fontSize: 11, color: _brand, fontWeight: FontWeight.bold)), Text(d['replyToText'] as String? ?? 'رسالة', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12))])),
                  if (d['type'] == 'gif' && d['gifUrl'] is String)
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(d['gifUrl'] as String, width: 220, fit: BoxFit.contain, errorBuilder: (_,__,___) => const Text('تعذر عرض GIF'))),
                  if (d['type'] == 'sticker') Center(child: Padding(padding: const EdgeInsets.all(5), child: Text(d['text'] as String? ?? '✨', style: const TextStyle(fontSize: 48)))),
                  if (d['type'] == 'image' && d['imageUrl'] is String)
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(d['imageUrl'] as String, width: 220, fit: BoxFit.cover, errorBuilder: (_,__,___) => const Text('تعذر عرض الصورة'))),
                  if (d['type'] == 'video' && d['videoUrl'] is String)
                    _DirectVideoMessage(url: d['videoUrl'] as String),
                  if (d['type'] == 'voice' && d['audioUrl'] is String)
                    _DirectVoicePlayer(url: d['audioUrl'] as String, durationSeconds: (d['durationSeconds'] as num?)?.toInt() ?? 0),
                  if ((d['text'] as String? ?? '').isNotEmpty) Text(d['text'] as String, style: const TextStyle(color: Color(0xFF171717), fontSize: 18, height: 1.65, fontWeight: FontWeight.w500)),
                  StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream: doc.reference.collection('reactions').snapshots(), builder: (c, rs) {
                    final counts = <String,int>{};
                    for (final r in rs.data?.docs ?? []) { final e = r.data()['emoji'] as String? ?? ''; counts[e] = (counts[e] ?? 0) + 1; }
                    if (counts.isEmpty) return const SizedBox.shrink();
                    return Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 8, children: counts.entries.map((e) => Text('${e.key} ${e.value}', style: const TextStyle(fontSize: 12))).toList()));
                  }),
                  if (mine && doc.id == latestOwnMessageId)
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _db.collection('conversations').doc(widget.conversationId)
                          .collection('readReceipts').doc(widget.otherUid).snapshots(),
                      builder: (context, receipt) {
                        final readAt = receipt.data?.data()?['lastReadAt'];
                        final sentAt = d['createdAt'];
                        final wasRead = readAt is Timestamp && sentAt is Timestamp
                            && !readAt.toDate().isBefore(sentAt.toDate());
                        return Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(wasRead ? Icons.done_all_rounded : Icons.done_rounded,
                                size: 13, color: wasRead ? Colors.blue : Colors.black45),
                            const SizedBox(width: 4),
                            Text(wasRead ? 'مقروءة' : 'تم الإرسال',
                                style: const TextStyle(fontSize: 10, color: Colors.black54)),
                          ]),
                        );
                      },
                    ),
                ]),
              )));
            }).toList());
          },
        )),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(10), child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (replyTo != null) Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: const Border(right: BorderSide(color: _brand, width: 3))), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('الرد على ${replyTo!['senderName']}', style: const TextStyle(color: _brand, fontWeight: FontWeight.bold, fontSize: 12)), Text(replyTo!['preview'] as String, maxLines: 1, overflow: TextOverflow.ellipsis)])), IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => replyTo = null), icon: const Icon(Icons.close, size: 18))])),
          Row(children: [
          IconButton(onPressed: busy ? null : sendImage, tooltip: 'إرسال صورة', icon: const Icon(Icons.image_outlined)),
          IconButton(onPressed: busy ? null : sendGif, tooltip: 'إرسال GIF متحرك', icon: const Icon(Icons.gif_box_rounded, color: Colors.deepPurple)),
          IconButton(onPressed: busy ? null : showStickerPacks, tooltip: 'حزم الملصقات', icon: const Icon(Icons.emoji_emotions_outlined, color: Colors.orange)),
          IconButton(onPressed: busy ? null : sendVideo, tooltip: 'إرسال فيديو', icon: const Icon(Icons.video_library_outlined)),
          IconButton(onPressed: busy ? null : toggleVoiceRecording, tooltip: recordingVoice ? 'إيقاف وإرسال التسجيل' : 'تسجيل رسالة صوتية', icon: Icon(recordingVoice ? Icons.stop_circle : Icons.mic, color: recordingVoice ? Colors.red : _brand)),
          Expanded(child: TextField(controller: controller, minLines: 1, maxLines: 4, maxLength: 1000, decoration: const InputDecoration(counterText: '', hintText: 'اكتب رسالة...', border: OutlineInputBorder()), onChanged: _handleTyping, onSubmitted: (_) => send())),
          const SizedBox(width: 8),
          IconButton.filled(onPressed: busy ? null : send, icon: const Icon(Icons.send)),
        ])]))),
          ]),
        ]),
      ),
    ),
  );
}

class _MemberMiniProfilePage extends StatelessWidget {
  final String uid, fallbackName;
  const _MemberMiniProfilePage({required this.uid, required this.fallbackName});
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('الملف الشخصي')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _db.collection('publicProfiles').doc(uid).snapshots(),
        builder: (context, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final d = s.data!.data() ?? {};
          final photo = d['photoUrl'] as String?;
          return ListView(padding: const EdgeInsets.all(20), children: [
            Center(child: CircleAvatar(radius: 48,
              backgroundImage: photo != null && photo.startsWith('https://') ? NetworkImage(photo) : null,
              child: photo == null || !photo.startsWith('https://') ? const Icon(Icons.person, size: 48) : null)),
            const SizedBox(height: 12),
            Center(child: Text(d['name'] as String? ?? fallbackName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
            if ((d['customTitle'] as String? ?? '').trim().isNotEmpty)
              Center(child: Padding(padding: const EdgeInsets.only(top: 7), child: MemberTitleBadge(title: (d['customTitle'] as String).trim(), colorValue: d['customTitleColor'] is int ? d['customTitleColor'] as int : null))),
            const SizedBox(height: 8),
            const Text('السيرة الذاتية', style: TextStyle(fontWeight: FontWeight.bold)),
            Text((d['bio'] as String?)?.trim().isNotEmpty == true ? d['bio'] as String : 'لم يضف العضو سيرة ذاتية بعد'),
          ]);
        },
      ),
    ),
  );
}

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الإشعارات'),
        actions: [
          IconButton(
            tooltip: 'تحديد الكل كمقروء',
            icon: const Icon(Icons.done_all_rounded),
            onPressed: () async {
              try {
                final snapshot = await _db.collection('notifications').where('recipientId', isEqualTo: _uid).limit(100).get();
                final unread = snapshot.docs.where((doc) => doc.data()['read'] != true).toList();
                if (unread.isEmpty) {
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('كل الإشعارات مقروءة بالفعل.')));
                  return;
                }
                final batch = _db.batch();
                for (final doc in unread) {
                  batch.update(doc.reference, {'read': true});
                }
                await batch.commit();
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديد الإشعارات المحمّلة كمقروءة.')));
              } catch (_) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تحديث الإشعارات.')));
              }
            },
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('notifications').where('recipientId', isEqualTo: _uid).limit(100).snapshots(),
        builder: (context, s) {
          if (s.hasError) return const Center(child: Text('تعذر تحميل الإشعارات'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.docs.isEmpty) return const Center(child: Text('ما عندك إشعارات حالياً'));
          final ordered = s.data!.docs.toList()
            ..sort((a, b) {
              final ad = a.data(), bd = b.data();
              final unreadOrder = (ad['read'] == true ? 1 : 0).compareTo(bd['read'] == true ? 1 : 0);
              if (unreadOrder != 0) return unreadOrder;
              final at = ad['createdAt'] is Timestamp ? (ad['createdAt'] as Timestamp).millisecondsSinceEpoch : 0;
              final bt = bd['createdAt'] is Timestamp ? (bd['createdAt'] as Timestamp).millisecondsSinceEpoch : 0;
              return bt.compareTo(at);
            });
          return ListView(children: ordered.map((doc) {
            final d = doc.data();
            return ListTile(
              leading: CircleAvatar(child: Icon(d['type'] == 'message' ? Icons.mail : Icons.notifications)),
              title: Text(d['text'] as String? ?? 'إشعار جديد'),
              subtitle: Text(d['actorName'] as String? ?? 'الملتقى'),
              trailing: d['read'] == true ? const Icon(Icons.done, color: Colors.green) : const Icon(Icons.circle, size: 9, color: _brand),
              onTap: () async {
                await doc.reference.update({'read': true});
                final targetType = (d['targetType'] ?? '').toString();
                final targetId = (d['targetId'] ?? d['messageId'] ?? '').toString();
                if (targetId.isNotEmpty && (targetType == 'publicMessage' || targetType == 'post' || targetType == 'watchRoom')) {
                  if (!context.mounted) return;
                  if (targetType == 'watchRoom') {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPartyRoomPage(roomId: targetId)));
                  } else {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => NotificationTargetPage(
                      targetId: targetId, isPost: targetType == 'post',
                      title: targetType == 'post' ? 'المنشور الذي أشار إليك' : 'الرسالة التي أشار إليك بها',
                    )));
                  }
                }
              },
            );
          }).toList());
        },
      ),
    ),
  );
}


class NotificationTargetPage extends StatelessWidget {
  final String targetId;
  final bool isPost;
  final String title;
  const NotificationTargetPage({super.key, required this.targetId, required this.isPost, required this.title});

  @override
  Widget build(BuildContext context) {
    final collection = isPost ? 'posts' : 'messages';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _db.collection(collection).doc(targetId).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('تعذر فتح المحتوى'));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            if (!snapshot.data!.exists) return const Center(child: Text('هذا المحتوى لم يعد متاحاً أو تم حذفه'));
            final data = snapshot.data!.data() ?? {};
            final author = (data['authorName'] ?? data['senderName'] ?? 'عضو').toString();
            final body = (data['text'] ?? data['caption'] ?? 'محتوى بدون نص').toString();
            final photo = (data['authorPhoto'] ?? '').toString();
            return ListView(padding: const EdgeInsets.all(18), children: [
              Card(
                elevation: 2,
                child: Padding(padding: const EdgeInsets.all(18), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      CircleAvatar(backgroundImage: photo.startsWith('http') ? NetworkImage(photo) : null,
                        child: !photo.startsWith('http') ? const Icon(Icons.person) : null),
                      const SizedBox(width: 10),
                      Expanded(child: Text(author, style: const TextStyle(fontWeight: FontWeight.bold))),
                      const Icon(Icons.alternate_email, color: _brand),
                    ]),
                    const SizedBox(height: 18),
                    SelectableText(body, style: const TextStyle(fontSize: 17, height: 1.6)),
                    if ((data['imageUrl'] ?? '').toString().startsWith('http')) ...[
                      const SizedBox(height: 14),
                      ClipRRect(borderRadius: BorderRadius.circular(14),
                        child: Image.network(data['imageUrl'].toString(), fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                    ],
                    const SizedBox(height: 12),
                    Text(isPost ? 'المنشور المشار إليه' : 'الرسالة المشار إليها',
                      style: const TextStyle(color: _brand, fontWeight: FontWeight.w700)),
                  ],
                )),
              ),
            ]);
          },
        ),
      ),
    );
  }
}


class MemberSafetyPage extends StatelessWidget {
  const MemberSafetyPage({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('الأمان والحظر')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('userBlocks').where('blockerId', isEqualTo: _uid).snapshots(),
        builder: (context, s) {
          if (s.hasError) return const Center(child: Text('تعذر تحميل قائمة الحظر'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.docs.isEmpty) return const Center(child: Text('قائمة الحظر فارغة'));
          return ListView(children: s.data!.docs.map((doc) {
            final d = doc.data();
            return ListTile(
              leading: const CircleAvatar(child: Icon(Icons.block)),
              title: Text(d['blockedName'] as String? ?? 'عضو'),
              subtitle: const Text('يمنع الرسائل الخاصة ويخفي رسائله من الدردشة العامة عندك'),
              trailing: TextButton(
                onPressed: () => doc.reference.delete(),
                child: const Text('إلغاء الحظر'),
              ),
            );
          }).toList());
        },
      ),
    ),
  );
}

class MemberSafetyActions extends StatelessWidget {
  final String uid, name;
  const MemberSafetyActions({super.key, required this.uid, required this.name});

  bool get _isFounder => FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';

  Future<bool> _isModerator() async => (await _db.collection('chatModerators').doc(_uid).get()).exists;

  Future<void> _report(BuildContext context) async {
    final reason = await showDialog<String>(context: context, builder: (c) => SimpleDialog(
      title: const Text('سبب الإبلاغ'),
      children: ['تنمّر أو إساءة', 'انتحال شخصية', 'محتوى غير مناسب', 'إزعاج أو رسائل مزعجة', 'احتيال أو تهديد']
        .map((v) => SimpleDialogOption(onPressed: () => Navigator.pop(c, v), child: Text(v))).toList(),
    ));
    if (reason == null) return;
    final me = await _db.collection('publicProfiles').doc(_uid).get();
    await _db.collection('reports').add({
      'type': 'user', 'targetId': uid, 'reportedUserId': uid,
      'reporterId': _uid, 'reporterName': me.data()?['name'] ?? 'عضو',
      'reportedName': name, 'reason': reason, 'status': 'new',
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال البلاغ للإدارة')));
  }

  Future<void> _moderate(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(context: context, showDragHandle: true, builder: (c) => Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('إجراءات الإدارة', style: TextStyle(fontWeight: FontWeight.bold))),
        ListTile(leading: const Icon(Icons.volume_off), title: const Text('كتم دقيقة'), onTap: () => Navigator.pop(c, 'mute_1m')),
        ListTile(leading: const Icon(Icons.volume_off), title: const Text('كتم ساعة'), onTap: () => Navigator.pop(c, 'mute_1h')),
        ListTile(leading: const Icon(Icons.volume_off), title: const Text('كتم يوم'), onTap: () => Navigator.pop(c, 'mute_1d')),
        ListTile(leading: const Icon(Icons.volume_off), title: const Text('كتم دائم'), onTap: () => Navigator.pop(c, 'mute_forever')),
        ListTile(leading: const Icon(Icons.logout), title: const Text('طرد مؤقت 24 ساعة'), onTap: () => Navigator.pop(c, 'kick_1d')),
        ListTile(leading: const Icon(Icons.block, color: Colors.red), title: const Text('حظر نهائي', style: TextStyle(color: Colors.red)), onTap: () => Navigator.pop(c, 'ban')),
        ListTile(leading: const Icon(Icons.lock_open), title: const Text('رفع جميع العقوبات'), onTap: () => Navigator.pop(c, 'clear')),
      ])),
    ));
    if (choice == null) return;
    final now = DateTime.now();
    final mute = choice.startsWith('mute');
    final duration = switch (choice) {
      'mute_1m' => const Duration(minutes: 1),
      'mute_1h' => const Duration(hours: 1),
      'mute_1d' || 'kick_1d' => const Duration(days: 1),
      _ => Duration.zero,
    };
    final data = <String, dynamic>{
      'uid': uid, 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': _uid,
      'reason': 'إجراء إداري من صفحة العضو',
      if (choice == 'clear') 'muteUntil': FieldValue.delete(),
      if (choice == 'clear') 'permanentMute': false,
      if (choice == 'clear') 'banUntil': FieldValue.delete(),
      if (choice == 'clear') 'permanentBan': false,
      if (mute && duration != Duration.zero) 'muteUntil': Timestamp.fromDate(now.add(duration)),
      if (choice == 'mute_forever') 'permanentMute': true,
      if (choice == 'kick_1d') 'banUntil': Timestamp.fromDate(now.add(duration)),
      if (choice == 'ban') 'permanentBan': true,
    };
    await _db.collection('userSanctions').doc(uid).set(data, SetOptions(merge: true));
    await _db.collection('adminLogs').add({
      'actorId': _uid, 'targetId': uid, 'targetName': name,
      'action': choice, 'createdAt': FieldValue.serverTimestamp(),
      'source': 'member_profile',
    });
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تسجيل الإجراء الإداري')));
  }

  @override
  Widget build(BuildContext context) {
    if (uid == _uid) return const SizedBox.shrink();
    final ref = _db.collection('userBlocks').doc('${_uid}_$uid');
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, s) {
        final blocked = s.data?.exists ?? false;
        return Column(children: [
          OutlinedButton.icon(
            icon: Icon(blocked ? Icons.check_circle_outline : Icons.block),
            label: Text(blocked ? 'إلغاء حظر الرسائل الخاصة' : 'حظر الرسائل الخاصة لهذا العضو'),
            onPressed: () async {
              if (blocked) { await ref.delete(); }
              else { await ref.set({'blockerId': _uid, 'blockedId': uid, 'blockedName': name, 'createdAt': FieldValue.serverTimestamp()}); }
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(blocked ? 'تم إلغاء الحظر' : 'تم حظر العضو')));
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.flag_outlined),
            label: const Text('الإبلاغ عن العضو'),
            onPressed: () => _report(context),
          ),
          if (_isFounder) FilledButton.tonalIcon(
            icon: const Icon(Icons.gavel), label: const Text('إدارة العضو: كتم / طرد / حظر'),
            onPressed: () => _moderate(context),
          ) else FutureBuilder<bool>(
            future: _isModerator(),
            builder: (context, role) => role.data == true ? FilledButton.tonalIcon(
              icon: const Icon(Icons.gavel), label: const Text('إدارة العضو: كتم / طرد / حظر'),
              onPressed: () => _moderate(context),
            ) : const SizedBox.shrink(),
          ),
        ]);
      },
    );
  }
}

class ModerationLogPage extends StatelessWidget {
  const ModerationLogPage({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('سجل المشرفين')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('adminLogs').orderBy('createdAt', descending: true).limit(200).snapshots(),
        builder: (context, s) {
          if (s.hasError) return const Center(child: Text('تعذر تحميل السجل. تحقق من صلاحيات الإدارة.'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.docs.isEmpty) return const Center(child: Text('لا توجد إجراءات مسجلة بعد'));
          return ListView(children: s.data!.docs.map((doc) {
            final d = doc.data();
            return ListTile(
              leading: const CircleAvatar(child: Icon(Icons.history)),
              title: Text('${d['action'] ?? 'إجراء إداري'} • ${d['targetName'] ?? d['targetId'] ?? ''}'),
              subtitle: Text('المشرف: ${d['actorId'] ?? '-'} • العضو: ${d['targetId'] ?? '-'}'),
              isThreeLine: true,
            );
          }).toList());
        },
      ),
    ),
  );
}


class FounderReportsPage extends StatelessWidget {
  const FounderReportsPage({super.key});
  bool get _isFounder => FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';
  @override
  Widget build(BuildContext context) {
    if (!_isFounder) return const Scaffold(body: Center(child: Text('هذه الصفحة للمؤسس فقط')));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مراجعة البلاغات')),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _db.collection('reports').limit(150).snapshots(),
          builder: (context, s) {
            if (s.hasError) return const Center(child: Text('تعذر تحميل البلاغات. انشر قواعد Firestore المحدّثة.'));
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            if (s.data!.docs.isEmpty) return const Center(child: Text('ماكو بلاغات حالياً'));
            return ListView(children: s.data!.docs.map((doc) {
              final d = doc.data();
              final done = d['status'] == 'reviewed';
              return Card(child: ListTile(
                leading: Icon(d['type'] == 'user' ? Icons.person : Icons.article, color: _brand),
                title: Text(d['reason'] as String? ?? 'بلاغ'),
                subtitle: Text('النوع: ${d['type'] ?? 'محتوى'} • المبلّغ: ${d['reporterName'] ?? d['reporterId'] ?? '-'}\\nالحساب المبلّغ عليه: ${d['reportedName'] ?? d['reportedUserId'] ?? d['targetId'] ?? '-'}\\nالسبب: ${d['reason'] ?? '-'}'),
                isThreeLine: true,
                trailing: PopupMenuButton<String>(
                  tooltip: 'إجراء إداري',
                  icon: Icon(done ? Icons.check_circle : Icons.gavel, color: done ? Colors.green : _brand),
                  onSelected: (action) async {
                    final target = (d['reportedUserId'] ?? d['targetId'] ?? '').toString();
                    if (action == 'review') {
                      await doc.reference.update({'status': 'reviewed', 'reviewedAt': FieldValue.serverTimestamp(), 'reviewedBy': _uid});
                    } else if (target.isNotEmpty) {
                      final sanction = <String, dynamic>{'uid': target, 'updatedBy': _uid, 'updatedAt': FieldValue.serverTimestamp(), 'reason': d['reason'] ?? 'بلاغ عضو'};
                      if (action == 'mute') sanction['muteUntil'] = Timestamp.fromDate(DateTime.now().add(const Duration(days: 1)));
                      if (action == 'ban') sanction['permanentBan'] = true;
                      if (action == 'clear') { sanction['muteUntil'] = FieldValue.delete(); sanction['permanentMute'] = false; sanction['banUntil'] = FieldValue.delete(); sanction['permanentBan'] = false; }
                      await _db.collection('userSanctions').doc(target).set(sanction, SetOptions(merge: true));
                      await _db.collection('adminLogs').add({'actorId': _uid, 'targetId': target, 'targetName': d['reportedName'] ?? target, 'action': action, 'createdAt': FieldValue.serverTimestamp(), 'source': 'report_review', 'reportId': doc.id});
                      await doc.reference.update({'status': 'reviewed', 'reviewedAt': FieldValue.serverTimestamp(), 'reviewedBy': _uid});
                    }
                  },
                  itemBuilder: (c) => [
                    const PopupMenuItem(value: 'review', child: Text('تحديد كمراجع')),
                    const PopupMenuItem(value: 'mute', child: Text('كتم يوم')),
                    const PopupMenuItem(value: 'ban', child: Text('حظر نهائي')),
                    const PopupMenuItem(value: 'clear', child: Text('رفع العقوبات')),
                  ],
                ),
              ));
            }).toList());
          },
        ),
      ),
    );
  }
}


class SavedPostsPage extends StatelessWidget {
  const SavedPostsPage({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('المنشورات المحفوظة')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('users').doc(_uid).collection('savedPosts').orderBy('savedAt', descending: true).limit(100).snapshots(),
        builder: (context, s) {
          if (s.hasError) return const Center(child: Text('تعذر تحميل المحفوظات'));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.docs.isEmpty) return const Center(child: Text('ما حفظت أي منشور لحد الآن'));
          return ListView(children: s.data!.docs.map((doc) {
            return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              future: _db.collection('posts').doc(doc.id).get(),
              builder: (context, post) {
                if (!post.hasData || !post.data!.exists) return const ListTile(title: Text('المنشور غير متاح'));
                final p = post.data!.data()!;
                return Card(child: ListTile(
                  leading: const Icon(Icons.bookmark, color: _brand),
                  title: Text(p['authorName'] as String? ?? 'عضو'),
                  subtitle: Text(p['text'] as String? ?? p['videoUrl'] as String? ?? 'منشور محفوظ', maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.bookmark_remove_outlined), onPressed: () => doc.reference.delete()),
                ));
              },
            );
          }).toList());
        },
      ),
    ),
  );
}

class SavePostControl extends StatelessWidget {
  final String postId;
  const SavePostControl({super.key, required this.postId});
  @override
  Widget build(BuildContext context) {
    final ref = _db.collection('users').doc(_uid).collection('savedPosts').doc(postId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: ref.snapshots(),
      builder: (context, s) {
        final saved = s.data?.exists ?? false;
        return IconButton(
          tooltip: saved ? 'إزالة من المحفوظات' : 'حفظ المنشور',
          onPressed: () async {
            if (saved) {
              await ref.delete();
            } else {
              await ref.set({'postId': postId, 'savedAt': FieldValue.serverTimestamp()});
            }
          },
          icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, color: saved ? _brand : null),
        );
      },
    );
  }
}


class _DirectVoicePlayer extends StatefulWidget {
  final String url;
  final int durationSeconds;
  const _DirectVoicePlayer({required this.url, required this.durationSeconds});
  @override State<_DirectVoicePlayer> createState() => _DirectVoicePlayerState();
}
class _DirectVoicePlayerState extends State<_DirectVoicePlayer> {
  late final AudioPlayer player;
  @override void initState() {
    super.initState();
    player = AudioPlayer();
    player.setUrl(widget.url).catchError((Object _) => Duration.zero);
  }
  @override void dispose() { player.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Container(
    width: 230, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(color: _brand.withValues(alpha: .08), borderRadius: BorderRadius.circular(12)),
    child: Row(children: [
      StreamBuilder<PlayerState>(stream: player.playerStateStream, builder: (context, snapshot) {
        final playing = snapshot.data?.playing ?? false;
        return IconButton(onPressed: () async { if (playing) { await player.pause(); } else { await player.play(); } },
          icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_fill, color: _brand, size: 32));
      }),
      Expanded(child: StreamBuilder<Duration?>(stream: player.durationStream, builder: (context, durationSnap) {
        final total = durationSnap.data ?? Duration(seconds: widget.durationSeconds);
        return StreamBuilder<Duration>(stream: player.positionStream, builder: (context, positionSnap) {
          final position = positionSnap.data ?? Duration.zero;
          final maxMs = total.inMilliseconds;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Slider(value: maxMs <= 0 ? 0 : position.inMilliseconds.clamp(0, maxMs).toDouble(),
              max: maxMs <= 0 ? 1 : maxMs.toDouble(),
              onChanged: maxMs <= 0 ? null : (v) => player.seek(Duration(milliseconds: v.round()))),
            Text('${position.inSeconds}s / ${total.inSeconds}s', style: const TextStyle(fontSize: 10)),
          ]);
        });
      })),
    ]),
  );
}

class _DirectVideoMessage extends StatelessWidget {
  final String url;
  const _DirectVideoMessage({required this.url});

  Future<void> _download(BuildContext context) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw const FormatException('رابط الفيديو غير صالح');
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('جارٍ تحميل الفيديو...')));
      final response = await http.get(uri).timeout(const Duration(minutes: 2));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw StateError('تعذر تنزيل الفيديو من الخادم');
      }
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/forum_video_${DateTime.now().microsecondsSinceEpoch}.mp4');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      await Gal.putVideo(file.path, album: 'Future Youth Forum');
      await file.delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الفيديو في معرض الهاتف')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر تحميل الفيديو: $e')));
      }
    }
  }

  @override Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: 250,
      child: Stack(alignment: Alignment.center, children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: const ColoredBox(color: Colors.black, child: Center(
            child: Icon(Icons.video_library_outlined, color: Colors.white54, size: 44),
          )),
        ),
        Positioned.fill(child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(
              builder: (_) => _FullScreenDirectVideoPage(url: url),
            )),
            child: const Center(child: Icon(Icons.play_circle_fill, color: Colors.white, size: 58)),
          ),
        )),
        Positioned(
          bottom: 6, left: 6,
          child: IconButton.filledTonal(
            tooltip: 'تحميل الفيديو',
            onPressed: () => _download(context),
            icon: const Icon(Icons.download),
          ),
        ),
        const Positioned(top: 8, right: 8, child: Icon(Icons.fullscreen, color: Colors.white)),
      ]),
    ),
  );
}

class _FullScreenDirectVideoPage extends StatefulWidget {
  final String url;
  const _FullScreenDirectVideoPage({required this.url});
  @override State<_FullScreenDirectVideoPage> createState() => _FullScreenDirectVideoPageState();
}

class _FullScreenDirectVideoPageState extends State<_FullScreenDirectVideoPage> {
  late final VideoPlayerController _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _ready = false;
  String? _error;

  @override void initState() {
    super.initState();
    _controller.initialize().then((_) async {
      if (!mounted) return;
      setState(() => _ready = true);
      // Start playback as soon as the recipient opens the video message.
      await _controller.play();
    }).catchError((Object error) {
      if (mounted) {
        setState(() => _error = 'تعذر تشغيل هذا الفيديو. قد تكون صيغته أو ترميزه غير مدعوم، أو أن رابط التخزين غير متاح.');
      }
    });
  }

  @override void dispose() { _controller.dispose(); super.dispose(); }

  Future<void> _seek(Duration offset) async {
    final current = _controller.value.position;
    final total = _controller.value.duration;
    var target = current + offset;
    if (target < Duration.zero) target = Duration.zero;
    if (target > total) target = total;
    await _controller.seekTo(target);
  }

  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('مشاهدة الفيديو'),
    ),
    body: Center(
      child: _error != null
        ? Text(_error!, style: const TextStyle(color: Colors.white))
        : !_ready
          ? const CircularProgressIndicator(color: Colors.white)
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AspectRatio(
                  aspectRatio: _controller.value.aspectRatio,
                  child: VideoPlayer(_controller),
                ),
                const SizedBox(height: 16),
                VideoProgressIndicator(
                  _controller,
                  allowScrubbing: true,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  colors: const VideoProgressColors(
                    playedColor: Colors.deepPurpleAccent,
                    bufferedColor: Colors.white38,
                    backgroundColor: Colors.white12,
                  ),
                ),
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _controller,
                  builder: (context, value, _) => Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        color: Colors.white,
                        onPressed: () => _seek(const Duration(seconds: -10)),
                        icon: const Icon(Icons.replay_10),
                      ),
                      IconButton.filled(
                        onPressed: () async {
                          if (value.isPlaying) {
                            await _controller.pause();
                          } else {
                            if (value.position >= value.duration) {
                              await _controller.seekTo(Duration.zero);
                            }
                            await _controller.play();
                          }
                        },
                        icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                      ),
                      IconButton(
                        color: Colors.white,
                        onPressed: () => _seek(const Duration(seconds: 10)),
                        icon: const Icon(Icons.forward_10),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    ),
  );
}
