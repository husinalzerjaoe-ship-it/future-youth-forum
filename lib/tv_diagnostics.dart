import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

/// Read-only checks for common Android TV connection problems.
class TvDiagnosticsPage extends StatefulWidget {
  const TvDiagnosticsPage({super.key});
  @override
  State<TvDiagnosticsPage> createState() => _TvDiagnosticsPageState();
}

class _TvDiagnosticsPageState extends State<TvDiagnosticsPage> {
  bool _running = false;
  DateTime? _checkedAt;
  final List<_DiagnosticResult> _results = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runChecks());
  }

  String _shortError(Object error) {
    final value = error.toString().replaceFirst('Exception: ', '');
    return value.length > 130 ? value.substring(0, 130) + '…' : value;
  }

  Future<void> _runChecks() async {
    if (_running) return;
    setState(() { _running = true; _results.clear(); });
    final results = <_DiagnosticResult>[];

    final internetWatch = Stopwatch()..start();
    try {
      final response = await http.get(
        Uri.parse('https://www.google.com/generate_204'),
      ).timeout(const Duration(seconds: 12));
      internetWatch.stop();
      results.add(_DiagnosticResult(
        'الاتصال بالإنترنت',
        response.statusCode == 204
            ? 'متصل بشكل طبيعي'
            : 'استجابة غير متوقعة: ' + response.statusCode.toString(),
        response.statusCode == 204,
        internetWatch.elapsedMilliseconds.toString() + ' ms',
      ));
    } catch (e) {
      internetWatch.stop();
      results.add(_DiagnosticResult(
        'الاتصال بالإنترنت',
        'تعذر الوصول: ' + _shortError(e),
        false,
        internetWatch.elapsedMilliseconds.toString() + ' ms',
      ));
    }

    final firestoreWatch = Stopwatch()..start();
    try {
      await FirebaseFirestore.instance
          .collection('cinemaCatalog')
          .where('status', isEqualTo: 'published')
          .limit(1)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      firestoreWatch.stop();
      results.add(_DiagnosticResult(
        'مكتبة Firestore',
        'نجح الاتصال وقراءة مكتبة السينما',
        true,
        firestoreWatch.elapsedMilliseconds.toString() + ' ms',
      ));
    } catch (e) {
      firestoreWatch.stop();
      results.add(_DiagnosticResult(
        'مكتبة Firestore',
        'فشل فحص القراءة: ' + _shortError(e),
        false,
        firestoreWatch.elapsedMilliseconds.toString() + ' ms',
      ));
    }

    try {
      await FirebaseFirestore.instance
          .collection('iptvSharedPlaylists')
          .limit(1)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      results.add(const _DiagnosticResult(
        'قوائم IPTV المشتركة',
        'نجح الاتصال وقراءة القوائم المشتركة',
        true,
        '',
      ));
    } catch (e) {
      results.add(_DiagnosticResult(
        'قوائم IPTV المشتركة',
        'فشل فحص القوائم: ' + _shortError(e),
        false,
        '',
      ));
    }

    try {
      await SharedPreferences.getInstance();
      results.add(const _DiagnosticResult(
        'الحفظ المحلي', 'التخزين المحلي متاح', true, '',
      ));
    } catch (e) {
      results.add(_DiagnosticResult(
        'الحفظ المحلي', 'تعذر فتح التخزين: ' + _shortError(e), false, '',
      ));
    }

    if (!mounted) return;
    setState(() {
      _results..clear()..addAll(results);
      _checkedAt = DateTime.now();
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: const Color(0xFF090815),
      appBar: AppBar(
        title: const Text('تشخيص التلفزيون'),
        actions: [
          IconButton(
            tooltip: 'إعادة الفحص',
            onPressed: _running ? null : _runChecks,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF332052), Color(0xFF142C3C)],
                  ),
                  border: Border.all(color: Colors.white12),
                ),
                child: const Row(children: [
                  Icon(Icons.health_and_safety_rounded,
                    color: Color(0xFFE8C477), size: 46),
                  SizedBox(width: 16),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('فحص اتصال التطبيق', style: TextStyle(
                        color: Colors.white, fontSize: 23,
                        fontWeight: FontWeight.w900)),
                      SizedBox(height: 6),
                      Text('فحوصات للإنترنت ومكتبة Firestore والحفظ المحلي.',
                        style: TextStyle(color: Colors.white70)),
                    ],
                  )),
                ]),
              ),
              const SizedBox(height: 18),
              if (_running) const Center(child: Padding(
                padding: EdgeInsets.all(28),
                child: CircularProgressIndicator())),
              for (final result in _results)
                Card(
                  color: const Color(0xFF17152A),
                  child: ListTile(
                    leading: Icon(
                      result.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                      color: result.ok ? Colors.greenAccent : Colors.orangeAccent,
                      size: 30,
                    ),
                    title: Text(result.title, style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(result.detail,
                        style: const TextStyle(color: Colors.white70)),
                    ),
                    trailing: result.duration.isEmpty ? null : Text(
                      result.duration,
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ),
                ),
              if (_checkedAt != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'آخر فحص: ' + TimeOfDay.fromDateTime(_checkedAt!).format(context),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white54),
                  ),
                ),
              const Text(
                'نجاح فحص الإنترنت لا يضمن عمل كل رابط بث؛ بعض المصادر تحتاج التطبيق الرسمي أو صلاحية خاصة. فحص Firestore يختبر قراءة مكتبة السينما فقط.',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _running ? null : _runChecks,
                icon: const Icon(Icons.fact_check_rounded),
                label: const Text('إعادة فحص جميع الخدمات'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DiagnosticResult {
  const _DiagnosticResult(this.title, this.detail, this.ok, this.duration);
  final String title;
  final String detail;
  final bool ok;
  final String duration;
}
