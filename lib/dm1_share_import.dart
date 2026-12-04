import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Receives plain-text URLs shared from DM1 and stores them as episode sources.
class Dm1ShareImport {
  static const MethodChannel _method = MethodChannel('loveverse/share');
  static const EventChannel _events = EventChannel('loveverse/share-events');
  static StreamSubscription<dynamic>? _subscription;
  static bool _busy = false;

  static void start(GlobalKey<NavigatorState> navigatorKey) {
    _subscription ??= _events.receiveBroadcastStream().listen(
      (value) => _handle(value?.toString(), navigatorKey),
      onError: (Object error) => debugPrint('DM1 share stream error: $error'),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _method.invokeMethod<String>('getInitialSharedText').then(
        (value) => _handle(value, navigatorKey),
      ).catchError((Object error) {
        debugPrint('DM1 initial share read failed: $error');
      });
    });
  }

  static Future<void> _handle(String? raw, GlobalKey<NavigatorState> key) async {
    if (_busy || raw == null || raw.trim().isEmpty) return;
    final match = RegExp(r'https?://[^\s<>"\u0027]+', caseSensitive: false).firstMatch(raw);
    if (match == null) return;
    final url = match.group(0)!.replaceAll(RegExp(r'[),.،؛]+$'), '');
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) return;
    _busy = true;
    try {
      final context = key.currentState?.overlay?.context;
      if (context == null) return;
      await _chooseEpisode(context, url);
    } catch (error) {
      debugPrint('DM1 share import failed: $error');
    } finally {
      _busy = false;
    }
  }

  static Future<void> _chooseEpisode(BuildContext context, String url) async {
    final snapshot = await FirebaseFirestore.instance
        .collection('cinemaCatalog')
        .where('status', isEqualTo: 'published')
        .get();
    if (!context.mounted) return;
    final works = snapshot.docs;
    if (works.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ماكو أعمال منشورة بالمكتبة حتى نضيف إلها الحلقة.')),
      );
      return;
    }
    String selectedId = works.first.id;
    final title = TextEditingController(text: 'الحلقة الجديدة');
    final season = TextEditingController(text: '1');
    final episode = TextEditingController(text: '1');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة رابط من DM1'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('اختار المسلسل أو الأنمي الذي تريد حفظ الرابط بداخله.'),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'العمل'),
                  items: works.map((work) => DropdownMenuItem(
                    value: work.id,
                    child: Text((work.data()['title'] ?? 'عمل بدون اسم').toString(),
                      overflow: TextOverflow.ellipsis),
                  )).toList(),
                  onChanged: (value) { if (value != null) setDialogState(() => selectedId = value); },
                ),
                TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم الحلقة')),
                Row(children: [
                  Expanded(child: TextField(controller: season, keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'الموسم'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: episode, keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'رقم الحلقة'))),
                ]),
                const SizedBox(height: 8),
                const Text('سيُحفظ الرابط كمصدر للحلقة، وقد تنتهي صلاحيته إذا كان رابط DM1 مؤقتاً.',
                  style: TextStyle(fontSize: 12)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الحلقة')),
            ],
          ),
        ),
      ),
    );
    if (accepted == true && title.text.trim().isNotEmpty) {
      await FirebaseFirestore.instance.collection('cinemaCatalog').doc(selectedId)
          .collection('episodes').add({
        'title': title.text.trim(),
        'season': int.tryParse(season.text.trim()) ?? 1,
        'episode': int.tryParse(episode.text.trim()) ?? 1,
        'sourceUrl': url,
        'sources': [{'name': 'DM1', 'url': url}],
        'subtitleUrl': '',
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ رابط DM1 داخل الحلقة بنجاح.')),
        );
      }
    }
    title.dispose();
    season.dispose();
    episode.dispose();
  }
}
