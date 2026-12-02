import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class V74SharedSpacePage extends StatefulWidget {
  const V74SharedSpacePage({super.key});
  @override
  State<V74SharedSpacePage> createState() => _V74SharedSpacePageState();
}

class _V74SharedSpacePageState extends State<V74SharedSpacePage>
    with SingleTickerProviderStateMixin {
  static const _spaceId = 'alfredo-fatima';
  final _db = FirebaseFirestore.instance;
  late final TabController _tabs;
  final _title = TextEditingController();
  final _body = TextEditingController();
  DateTime _openAt = DateTime.now().add(const Duration(days: 7));
  bool _saving = false;

  CollectionReference<Map<String, dynamic>> get _notes =>
      _db.collection('sharedSpaces').doc(_spaceId).collection('notes');
  CollectionReference<Map<String, dynamic>> get _capsules =>
      _db.collection('sharedSpaces').doc(_spaceId).collection('capsules');
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  String get _name {
    final user = FirebaseAuth.instance.currentUser;
    return user?.displayName?.trim().isNotEmpty == true
        ? user!.displayName!.trim() : 'عضو';
  }

  @override
  void initState() { super.initState(); _tabs = TabController(length: 2, vsync: this); }
  @override
  void dispose() { _tabs.dispose(); _title.dispose(); _body.dispose(); super.dispose(); }

  Future<void> _compose({required bool capsule}) async {
    _title.clear(); _body.clear();
    _openAt = DateTime.now().add(const Duration(days: 7));
    final ok = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(18, 8, 18, MediaQuery.viewInsetsOf(context).bottom + 22),
          child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(capsule ? 'رسالة للمستقبل' : 'ملاحظة مشتركة',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(controller: _title, maxLength: 90,
                  decoration: const InputDecoration(labelText: 'العنوان')),
              TextField(controller: _body, maxLength: 2500, minLines: 3, maxLines: 7,
                  decoration: const InputDecoration(labelText: 'اكتب هنا')),
              if (capsule) ListTile(
                contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event),
                title: const Text('موعد فتح الرسالة'),
                subtitle: Text(_openAt.day.toString() + '/' + _openAt.month.toString() + '/' + _openAt.year.toString()),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _openAt.isBefore(DateTime.now()) ? DateTime.now().add(const Duration(days: 1)) : _openAt,
                    firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650)));
                  if (picked != null) setSheetState(() => _openAt = picked);
                },
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.pop(sheetContext, true), child: const Text('حفظ')),
            ],
          )),
        ),
      ),
    );
    if (ok != true || _title.text.trim().isEmpty || _body.text.trim().isEmpty || _uid.isEmpty) return;
    setState(() => _saving = true);
    try {
      final data = <String, dynamic>{
        'title': _title.text.trim(), 'body': _body.text.trim(),
        'ownerId': _uid, 'ownerName': _name,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (capsule) data['openAt'] = Timestamp.fromDate(_openAt);
      await (capsule ? _capsules : _notes).add(data);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(capsule ? 'انحفظت رسالتك للمستقبل' : 'انحفظت الملاحظة المشتركة')));
    } on FirebaseException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر الحفظ: ' + (e.message ?? e.code))));
    } finally { if (mounted) setState(() => _saving = false); }
  }

  Future<void> _delete(CollectionReference<Map<String, dynamic>> collection, String id, String ownerId) async {
    if (_uid == ownerId) await collection.doc(id).delete();
  }

  @override
  Widget build(BuildContext context) {
    if (_uid.isEmpty) return const Scaffold(body: Center(child: Text('سجّل الدخول حتى تستخدم المساحة المشتركة')));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مساحتنا المشتركة'),
          bottom: TabBar(controller: _tabs, tabs: const [
            Tab(icon: Icon(Icons.sticky_note_2_outlined), text: 'ملاحظاتنا'),
            Tab(icon: Icon(Icons.hourglass_bottom), text: 'رسائل المستقبل'),
          ])),
        body: TabBarView(controller: _tabs, children: [
          _streamList(_notes, capsule: false), _streamList(_capsules, capsule: true),
        ]),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _saving ? null : () => _compose(capsule: _tabs.index == 1),
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
          label: Text(_tabs.index == 1 ? 'رسالة جديدة' : 'ملاحظة جديدة'),
        ),
      ),
    );
  }

  Widget _streamList(CollectionReference<Map<String, dynamic>> collection, {required bool capsule}) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: collection.orderBy('createdAt', descending: true).limit(100).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Padding(
          padding: const EdgeInsets.all(24), child: Text('تعذر تحميل المحتوى: ' + snapshot.error.toString())));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) return Center(child: Padding(
          padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(capsule ? Icons.hourglass_empty : Icons.note_alt_outlined, size: 54, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text(capsule ? 'بعد ماكو رسائل للمستقبل' : 'مساحتكم بعده فارغة'),
            const SizedBox(height: 6),
            const Text('أضيفوا أول ذكرى أو ملاحظة حتى تبقى محفوظة بينكم', textAlign: TextAlign.center),
          ])));
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 90), itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index]; final data = doc.data();
            final ownerId = data['ownerId'] as String? ?? '';
            final openAt = data['openAt'] is Timestamp ? (data['openAt'] as Timestamp).toDate() : DateTime.fromMillisecondsSinceEpoch(0);
            final locked = capsule && openAt.isAfter(DateTime.now());
            return Card(margin: const EdgeInsets.only(bottom: 12), child: ExpansionTile(
              leading: CircleAvatar(child: Icon(locked ? Icons.lock_clock : capsule ? Icons.mark_email_read_outlined : Icons.notes_rounded)),
              title: Text(data['title'] as String? ?? 'بدون عنوان', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(capsule
                ? (locked ? 'تُفتح بتاريخ ' + openAt.day.toString() + '/' + openAt.month.toString() + '/' + openAt.year.toString() : 'رسالة جاهزة للقراءة')
                : 'بواسطة ' + (data['ownerName'] as String? ?? 'عضو')),
              children: [Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(locked ? 'هذه الرسالة مقفلة إلى موعدها.' : data['body'] as String? ?? ''),
                  if (ownerId == _uid) Align(alignment: Alignment.centerLeft,
                    child: TextButton.icon(onPressed: () => _delete(collection, doc.id, ownerId),
                      icon: const Icon(Icons.delete_outline), label: const Text('حذف'))),
                ]))],
            ));
          },
        );
      },
    );
  }
}
