import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class TvDeveloperCenterPage extends StatefulWidget {
  const TvDeveloperCenterPage({super.key});
  @override
  State<TvDeveloperCenterPage> createState() => _TvDeveloperCenterPageState();
}

class _TvDeveloperCenterPageState extends State<TvDeveloperCenterPage> {
  static const _founderEmail = 'husinalzerjaoe@gmail.com';
  static const _developerName = 'Alfredo';
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _version = TextEditingController();
  final _apkUrl = TextEditingController();
  final _notes = TextEditingController();
  bool _busy = false;
  bool get _isFounder => (FirebaseAuth.instance.currentUser?.email ?? '').toLowerCase() == _founderEmail;

  @override
  void dispose() {
    _title.dispose(); _body.dispose(); _version.dispose(); _apkUrl.dispose(); _notes.dispose();
    super.dispose();
  }

  Future<void> _publishPost() async {
    if (!_isFounder || _title.text.trim().isEmpty || _body.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.collection('tvDeveloperPosts').add({
        'title': _title.text.trim(), 'body': _body.text.trim(),
        'developerName': _developerName, 'createdBy': FirebaseAuth.instance.currentUser!.uid,
        'createdAt': FieldValue.serverTimestamp(), 'type': 'announcement',
      });
      _title.clear(); _body.clear();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نشر إعلان المطور')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر النشر: $e')));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _publishRelease() async {
    if (!_isFounder || _version.text.trim().isEmpty || _apkUrl.text.trim().isEmpty) return;
    final uri = Uri.tryParse(_apkUrl.text.trim());
    if (uri == null || uri.scheme != 'https') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('رابط التحديث لازم يبدأ بـ https')));
      return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseFirestore.instance.collection('tvAppConfig').doc('stable').set({
        'version': _version.text.trim(), 'apkUrl': uri.toString(),
        'releaseNotes': _notes.text.trim(), 'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': FirebaseAuth.instance.currentUser!.uid,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم نشر معلومات التحديث')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر نشر التحديث: $e')));
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _openUpdate(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF080713),
        appBar: AppBar(title: const Text('المطور والتحديثات'), backgroundColor: const Color(0xFF151027)),
        body: ListView(padding: const EdgeInsets.all(24), children: [
          _panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('عن التطبيق', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('عالم الأفلام والرياضة', style: TextStyle(color: Colors.white, fontSize: 20)),
            const SizedBox(height: 5),
            const Text('تطوير: Alfredo', style: TextStyle(color: Color(0xFFE8C477), fontSize: 17, fontWeight: FontWeight.bold)),
            const Text('إعلانات المطور • أخبار التحديثات • قواعد الاستخدام', style: TextStyle(color: Colors.white60)),
          ])),
          const SizedBox(height: 16),
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: db.collection('tvAppConfig').doc('stable').snapshots(),
            builder: (context, snap) {
              final d = snap.data?.data();
              if (d == null) return const SizedBox.shrink();
              final url = (d['apkUrl'] ?? '').toString();
              return _panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('آخر تحديث متاح', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold)),
                Text('الإصدار: ${d['version'] ?? '—'}', style: const TextStyle(color: Colors.white70)),
                if ((d['releaseNotes'] ?? '').toString().isNotEmpty) Text(d['releaseNotes'].toString(), style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: url.startsWith('https://') ? () => _openUpdate(url) : null,
                  icon: const Icon(Icons.system_update), label: const Text('تنزيل التحديث')),
                const SizedBox(height: 6),
                const Text('سيطلب Android تثبيت التحديث فوق النسخة الحالية إذا كان التوقيع ومعرّف التطبيق متطابقين؛ لا تحذف التطبيق.', style: TextStyle(color: Colors.white54, fontSize: 12)),
              ]));
            },
          ),
          if (_isFounder) ...[
            const SizedBox(height: 16),
            _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('نشر إعلان أو قواعد', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              _field(_title, 'عنوان الإعلان'),
              _field(_body, 'اكتب التحديث القادم أو القواعد أو التنبيه', lines: 4),
              FilledButton.icon(onPressed: _busy ? null : _publishPost, icon: const Icon(Icons.publish), label: const Text('نشر الإعلان')),
              const Divider(height: 30),
              const Text('نشر إصدار جديد', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              _field(_version, 'رقم الإصدار مثل 1.0.2'),
              _field(_apkUrl, 'رابط APK مباشر وآمن (HTTPS)'),
              _field(_notes, 'ملاحظات الإصدار', lines: 3),
              FilledButton.icon(onPressed: _busy ? null : _publishRelease, icon: const Icon(Icons.system_update_alt), label: const Text('نشر التحديث')),
            ])),
          ],
          const SizedBox(height: 18),
          const Text('إعلانات المطور', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: db.collection('tvDeveloperPosts').orderBy('createdAt', descending: true).limit(50).snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Text('تعذر تحميل الإعلانات: ${snap.error}', style: const TextStyle(color: Colors.redAccent));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              if (snap.data!.docs.isEmpty) return const Text('لا توجد إعلانات حالياً', style: TextStyle(color: Colors.white54));
              return Column(children: snap.data!.docs.map((doc) {
                final d = doc.data();
                return Padding(padding: const EdgeInsets.only(bottom: 10), child: _panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((d['title'] ?? '').toString(), style: const TextStyle(color: Color(0xFFE8C477), fontSize: 19, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text((d['body'] ?? '').toString(), style: const TextStyle(color: Colors.white, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text('المطور: ${d['developerName'] ?? _developerName}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                ])));
              }).toList());
            },
          ),
        ]),
      ),
    );
  }

  Widget _field(TextEditingController c, String hint, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(controller: c, maxLines: lines, style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(hintText: hint, hintStyle: const TextStyle(color: Colors.white38),
        filled: true, fillColor: const Color(0xFF211B34), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
  );

  Widget _panel(Widget child) => Container(
    padding: const EdgeInsets.all(18), margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(color: const Color(0xFF171327), borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0x447E5CC2))), child: child);
}
