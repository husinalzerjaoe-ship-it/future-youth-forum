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
  final List<Offset> _activePoints = <Offset>[];
  final _title = TextEditingController();
  final _body = TextEditingController();
  DateTime _openAt = DateTime.now().add(const Duration(days: 7));
  static const int _inkColor = 0xFF8B78FF;
  bool _saving = false;

  CollectionReference<Map<String, dynamic>> get _notes =>
      _db.collection('sharedSpaces').doc(_spaceId).collection('notes');
  CollectionReference<Map<String, dynamic>> get _capsules =>
      _db.collection('sharedSpaces').doc(_spaceId).collection('capsules');
  CollectionReference<Map<String, dynamic>> get _strokes =>
      _db.collection('sharedSpaces').doc(_spaceId).collection('strokes');
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  String get _name {
    final user = FirebaseAuth.instance.currentUser;
    return user?.displayName?.trim().isNotEmpty == true
        ? user!.displayName!.trim() : 'عضو';
  }

  @override
  void initState() { super.initState(); _tabs = TabController(length: 3, vsync: this); }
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
            Tab(icon: Icon(Icons.draw_rounded), text: 'الرسم المشترك'),
          ])),
        body: TabBarView(controller: _tabs, children: [
          _streamList(_notes, capsule: false), _streamList(_capsules, capsule: true), _sharedBoard(),
        ]),
        floatingActionButton: _tabs.index == 2 ? null : FloatingActionButton.extended(
          onPressed: _saving ? null : () => _compose(capsule: _tabs.index == 1),
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add),
          label: Text(_tabs.index == 1 ? 'رسالة جديدة' : 'ملاحظة جديدة'),
        ),
      ),
    );
  }


  Widget _sharedBoard() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _strokes.orderBy('createdAt', descending: false).limit(250).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('تعذر فتح اللوحة: ' + snapshot.error.toString()));
        final strokes = snapshot.data?.docs.map((d) => d.data()).toList() ?? <Map<String, dynamic>>[];
        return Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(children: [
              const Expanded(child: Text('ارسموا معاً — التغييرات تظهر للأعضاء المتصلين',
                  style: TextStyle(fontWeight: FontWeight.w600))),
              TextButton.icon(
                onPressed: _clearMyStrokes,
                icon: const Icon(Icons.cleaning_services_outlined),
                label: const Text('محو رسوماتي'),
              ),
            ]),
          ),
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) => setState(() {
                _activePoints
                  ..clear()
                  ..add(Offset(details.localPosition.dx / size.width, details.localPosition.dy / size.height));
              }),
              onPanUpdate: (details) => setState(() {
                _activePoints.add(Offset(
                  (details.localPosition.dx / size.width).clamp(0.0, 1.0),
                  (details.localPosition.dy / size.height).clamp(0.0, 1.0),
                ));
              }),
              onPanEnd: (_) async {
                final points = _activePoints.map((p) => <String, double>{'x': p.dx, 'y': p.dy}).toList();
                _activePoints.clear();
                if (points.length < 2 || _uid.isEmpty) { if (mounted) setState(() {}); return; }
                try {
                  await _strokes.add({
                    'points': points, 'color': _inkColor, 'ownerId': _uid,
                    'ownerName': _name, 'createdAt': FieldValue.serverTimestamp(),
                  });
                } catch (e) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تعذر حفظ الرسم: ' + e.toString())));
                }
                if (mounted) setState(() {});
              },
              child: CustomPaint(
                size: Size.infinite,
                painter: _SharedBoardPainter(strokes, _activePoints),
              ),
            );
          })),
        ]);
      },
    );
  }

  Future<void> _clearMyStrokes() async {
    final own = await _strokes.where('ownerId', isEqualTo: _uid).limit(250).get();
    final batch = _db.batch();
    for (final doc in own.docs) { batch.delete(doc.reference); }
    await batch.commit();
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


class _SharedBoardPainter extends CustomPainter {
  const _SharedBoardPainter(this.strokes, this.active);
  final List<Map<String, dynamic>> strokes;
  final List<Offset> active;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = const Color(0xFFF8F7FC);
    canvas.drawRect(Offset.zero & size, background);
    final grid = Paint()..color = const Color(0xFFE8E5F0)..strokeWidth = 0.6;
    for (double x = 0; x < size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final stroke in strokes) {
      final raw = stroke['points'];
      if (raw is! List || raw.length < 2) continue;
      final pts = raw.whereType<Map>().map((p) => Offset(
        ((p['x'] as num?)?.toDouble() ?? 0) * size.width,
        ((p['y'] as num?)?.toDouble() ?? 0) * size.height,
      )).toList();
      _draw(canvas, size, pts, Color(stroke['color'] as int? ?? 0xFF8B78FF));
    }
    _draw(canvas, size, active, const Color(0xFF8B78FF));
  }

  void _draw(Canvas canvas, Size size, List<Offset> points, Color color) {
    if (points.length < 2) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(points.first.dx * size.width, points.first.dy * size.height);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx * size.width, point.dy * size.height);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SharedBoardPainter oldDelegate) =>
      oldDelegate.strokes != strokes || oldDelegate.active != active;
}
