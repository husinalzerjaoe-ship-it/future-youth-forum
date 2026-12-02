import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lottie/lottie.dart';
import 'media_upload_service.dart';
import 'download_service.dart';

class StickerLibraryPage extends StatefulWidget {
  final bool selectMode;
  const StickerLibraryPage({super.key, this.selectMode = false});
  @override State<StickerLibraryPage> createState() => _StickerLibraryPageState();
}

class _StickerLibraryPageState extends State<StickerLibraryPage> {
  final _db = FirebaseFirestore.instance;
  final _user = FirebaseAuth.instance.currentUser!;
  bool _uploading = false;
  String _category = 'الكل';
  static const _categories = ['الكل','حب','ضحك','أنمي','تفاعل','الفريدو وفاطمه','منشوراتي'];

  bool get _founder => _user.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';

  Future<void> _createPack({bool video = false, bool photo = false}) async {
    final title = TextEditingController();
    final description = TextEditingController();
    List<PlatformFile> files = [];
    XFile? pickedVideo;
    if (photo) {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (f != null) files = [PlatformFile(name: f.name, path: f.path, size: await File(f.path).length())];
    } else if (video) {
      pickedVideo = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 6));
    } else {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowMultiple: true, withData: false,
        allowedExtensions: const ['gif','webp','png','json','mp4'],
      );
      files = result?.files.where((f) => f.path != null).take(20).toList() ?? [];
    }
    if ((files.isEmpty && pickedVideo == null) || !mounted) return;
    final ok = await showDialog<bool>(context: context, builder: (c) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('إنشاء حزمة ملصقات'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, maxLength: 40, decoration: const InputDecoration(labelText: 'اسم الحزمة')),
          TextField(controller: description, maxLength: 120, decoration: const InputDecoration(labelText: 'وصف اختياري')),
          const SizedBox(height: 8),
          Text('عدد الملفات: ${pickedVideo == null ? files.length : 1} من 20'),
          const Text('ستُرسل الحزمة للمراجعة قبل ظهورها للجميع.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إرسال للمراجعة')),
        ],
      ),
    ));
    if (ok != true || title.text.trim().isEmpty || !mounted) return;
    setState(() => _uploading = true);
    try {
      final entries = <Map<String,dynamic>>[];
      final sources = <XFile>[
        if (pickedVideo != null) pickedVideo!,
        ...files.map((f) => XFile(f.path!, name: f.name)),
      ];
      for (final source in sources) {
        final ext = source.name.toLowerCase().split('.').last;
        final format = ext == 'json' ? 'lottie' : ext == 'mp4' ? 'mp4' : ext;
        if (!['gif','webp','png','lottie','mp4'].contains(format)) continue;
        final url = await uploadForumMedia(source, folder: 'stickers');
        entries.add({
          'id': '${DateTime.now().microsecondsSinceEpoch}_${entries.length}',
          'url': url, 'format': format, 'fileName': source.name,
        });
      }
      if (entries.isEmpty) throw StateError('لم يتم اختيار صيغة ملصق مدعومة.');
      await _db.collection('stickerPacks').add({
        'title': title.text.trim(), 'description': description.text.trim(),
        'category': _category == 'الكل' || _category == 'منشوراتي' ? 'متنوع' : _category,
        'ownerId': _user.uid, 'ownerName': _user.displayName ?? 'عضو',
        'coverUrl': entries.first['url'], 'stickers': entries,
        'stickerCount': entries.length, 'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم رفع الحزمة وإرسالها للمراجعة.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر إنشاء الحزمة: $e')));
    } finally {
      title.dispose(); description.dispose();
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save(Map<String,dynamic> pack, Map<String,dynamic> sticker) async {
    final id = '${pack['id']}_${sticker['id']}';
    await _db.collection('users').doc(_user.uid).collection('savedStickers').doc(id).set({
      'packId': pack['id'], 'stickerId': sticker['id'], 'title': pack['title'],
      'url': sticker['url'], 'format': sticker['format'], 'savedAt': FieldValue.serverTimestamp(),
    });
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أُضيف إلى ملصقاتي.')));
  }

  Future<void> _download(Map<String,dynamic> sticker) async {
    try {
      final format = (sticker['format'] ?? 'png').toString();
      final url = sticker['url'] as String;
      await ForumDownloadService.download(url, 'alfredo_sticker_${DateTime.now().millisecondsSinceEpoch}.${format == 'lottie' ? 'json' : format}');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('بدأ تنزيل الملصق.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر التنزيل: $e')));
    }
  }

  Future<void> _approve(String id) async {
    await _db.collection('stickerPacks').doc(id).update({
      'status': 'approved', 'approvedBy': _user.uid, 'approvedAt': FieldValue.serverTimestamp(),
    });
  }

  Widget _preview(Map<String,dynamic> sticker) {
    final url = (sticker['url'] ?? '').toString();
    switch ((sticker['format'] ?? '').toString()) {
      case 'lottie':
        return Lottie.network(url, repeat: true, errorBuilder: (_, __, ___) => const Icon(Icons.animation));
      case 'mp4':
        return const Icon(Icons.play_circle_fill, size: 52, color: Colors.white70);
      default:
        return Image.network(url, fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined));
    }
  }

  Widget _packCard(QueryDocumentSnapshot<Map<String,dynamic>> doc) {
    final d = doc.data();
    final pack = {...d, 'id': doc.id};
    final items = (d['stickers'] as List? ?? []).whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList();
    return Card(
      color: const Color(0xFF1D1B2B), margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d['title'] ?? 'حزمة ملصقات', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            Text('${d['ownerName'] ?? 'عضو'} • ${items.length} ملصق', style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ])),
          if (_founder && d['status'] == 'pending')
            IconButton(tooltip: 'موافقة ونشر', onPressed: () => _approve(doc.id), icon: const Icon(Icons.verified, color: Colors.greenAccent)),
          if (d['ownerId'] == _user.uid && d['status'] == 'pending')
            IconButton(tooltip: 'حذف الحزمة المعلقة', onPressed: () => doc.reference.delete(), icon: const Icon(Icons.delete_outline, color: Colors.white70)),
        ]),
        if ((d['description'] ?? '').toString().isNotEmpty)
          Text(d['description'], style: const TextStyle(color: Colors.white60, fontSize: 12)),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length, gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, crossAxisSpacing: 8, mainAxisSpacing: 8),
          itemBuilder: (c, i) {
            final sticker = items[i];
            return InkWell(
              onTap: () {
                if (widget.selectMode) { Navigator.pop(context, sticker); return; }
                showModalBottomSheet<void>(context: context, builder: (sheet) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: SafeArea(child: Wrap(children: [
                    ListTile(leading: const Icon(Icons.bookmark_add_outlined), title: const Text('حفظ في ملصقاتي'), onTap: () { Navigator.pop(sheet); _save(pack, sticker); }),
                    ListTile(leading: const Icon(Icons.download_outlined), title: const Text('تنزيل إلى الجهاز'), onTap: () { Navigator.pop(sheet); _download(sticker); }),
                  ])),
                ));
              },
              child: Container(decoration: BoxDecoration(color: const Color(0xFF302B45), borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.all(7), child: _preview(sticker)),
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, children: items.map((sticker) => OutlinedButton.icon(
          onPressed: () => _save(pack, sticker),
          icon: const Icon(Icons.bookmark_add_outlined, size: 15), label: const Text('حفظ'),
        )).toList()),
      ])),
    );
  }

  @override Widget build(BuildContext context) {
    final uid = _user.uid;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: const Color(0xFF100F17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF171522), foregroundColor: Colors.white,
        title: const Text('مكتبة ملصقات عالم الفريدو وفاطمه'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) { if (v == 'photo') _createPack(photo: true); if (v == 'video') _createPack(video: true); if (v == 'files') _createPack(); },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'photo', child: Text('إنشاء ملصق من صورة')),
              PopupMenuItem(value: 'video', child: Text('تحويل مقطع قصير إلى ملصق فيديو')),
              PopupMenuItem(value: 'files', child: Text('رفع GIF / WebP / PNG / Lottie')),
            ],
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: Column(children: [
        SizedBox(height: 52, child: ListView(scrollDirection: Axis.horizontal, children: _categories.map((c) =>
          Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8), child: ChoiceChip(
            label: Text(c), selected: _category == c, onSelected: (_) => setState(() => _category = c),
          ))).toList())),
        if (_uploading) const LinearProgressIndicator(),
        Expanded(child: ListView(children: [
          if (_founder || _category == 'منشوراتي')
            StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
              stream: (_founder
                ? _db.collection('stickerPacks').where('status', isEqualTo: 'pending')
                : _db.collection('stickerPacks').where('ownerId', isEqualTo: uid).where('status', isEqualTo: 'pending')).limit(40).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData || snap.data!.docs.isEmpty) return const SizedBox.shrink();
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(padding: const EdgeInsets.all(12), child: Text(_founder ? 'حزم تنتظر موافقتك' : 'حزمي قيد المراجعة', style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold))),
                  ...snap.data!.docs.map(_packCard),
                ]);
              },
            ),
          StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
            stream: _db.collection('stickerPacks').where('status', isEqualTo: 'approved').limit(80).snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Padding(padding: const EdgeInsets.all(20), child: Text('تعذر تحميل المكتبة: ${snap.error}', style: const TextStyle(color: Colors.white70)));
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()));
              var docs = snap.data!.docs;
              if (_category == 'منشوراتي') docs = docs.where((d) => d.data()['ownerId'] == uid).toList();
              else if (_category != 'الكل') docs = docs.where((d) => d.data()['category'] == _category).toList();
              if (docs.isEmpty) return const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('لا توجد حزم منشورة بهذا التصنيف بعد.', style: TextStyle(color: Colors.white70))));
              return Column(children: docs.map(_packCard).toList());
            },
          ),
        ])),
        Padding(padding: const EdgeInsets.all(8), child: Text('الضغط على الملصق يختاره للإرسال • الحزم الجديدة تظهر بعد موافقة الإدارة',
          style: TextStyle(color: Colors.white.withValues(alpha: .6), fontSize: 11))),
      ]),
    ));
  }
}
