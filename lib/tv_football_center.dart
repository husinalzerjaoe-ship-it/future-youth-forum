import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'match_center.dart';
import 'football_news.dart';
import 'universal_media_player.dart';

class TvFootballCenterPage extends StatefulWidget {
  const TvFootballCenterPage({super.key});
  @override
  State<TvFootballCenterPage> createState() => _TvFootballCenterPageState();
}

class _TvFootballCenterPageState extends State<TvFootballCenterPage> {
  static const _key = 'loveverse_tv_football_sources_v1';
  static const _official = <_FootballSource>[
    _FootballSource('beIN SPORTS', 'https://www.beinsports.com/ar-mena', 'الموقع الرسمي • البث حسب الاشتراك والمنطقة', official: true),
    _FootballSource('TOD', 'https://www.tod.tv/', 'منصة رياضية رسمية • قد تتطلب اشتراكاً', official: true),
    _FootballSource('1001', 'https://1001.tv/', 'منصة عراقية • باقات TOD عبر الشراكة', official: true),
    _FootballSource('SSC الرياضية', 'https://ssc.tv/', 'الموقع الرسمي • تحقق من التوفر في منطقتك', official: true),
    _FootballSource('أبوظبي الرياضية', 'https://www.adsports.ae/', 'الموقع الرسمي للقنوات والبرامج', official: true),
    _FootballSource('قنوات الكأس', 'https://www.alkass.net/', 'الموقع الرسمي • البث حسب الحقوق', official: true),
    _FootballSource('شبكة الإعلام العراقي', 'https://imn.iq/', 'الموقع الرسمي للشبكة العراقية', official: true),
  ];
  final List<_FootballSource> _custom = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        final value = jsonDecode(raw);
        if (value is List) {
          _custom.addAll(value.whereType<Map>().map((e) => _FootballSource.fromJson(Map<String, dynamic>.from(e))));
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_custom.map((e) => e.toJson()).toList()));
  }

  Future<void> _add() async => _editSource();

  Future<void> _edit(_FootballSource source) async => _editSource(source);

  Future<void> _editSource([_FootballSource? existing]) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final url = TextEditingController(text: existing?.url ?? '');
    final key = GlobalKey<FormState>();
    final added = await showDialog<_FootballSource>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'إضافة مصدر كرة قدم' : 'تعديل مصدر كرة قدم'),
          content: Form(
            key: key,
            child: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: name, autofocus: true,
                decoration: const InputDecoration(labelText: 'اسم القناة أو المصدر'),
                validator: (v) => v == null || v.trim().isEmpty ? 'اكتب اسم المصدر' : null),
              const SizedBox(height: 12),
              TextFormField(controller: url, textDirection: TextDirection.ltr, keyboardType: TextInputType.url,
                decoration: const InputDecoration(labelText: 'رابط الموقع أو البث المصرّح لك به'),
                validator: (v) {
                  final u = Uri.tryParse((v ?? '').trim());
                  return u == null || !{'http','https'}.contains(u.scheme) || u.host.isEmpty ? 'أدخل رابط HTTP أو HTTPS صحيح' : null;
                }),
              const SizedBox(height: 8),
              const Text('أضف روابط تملك حق استخدامها. القنوات المحمية تحتاج التطبيق الرسمي أو اشتراكاً.',
                style: TextStyle(fontSize: 12, color: Colors.white60)),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              if (key.currentState?.validate() != true) return;
              Navigator.pop(ctx, _FootballSource(name.text.trim(), url.text.trim(), existing?.description ?? 'مصدر مخصص أضفته بنفسك'));
            }, child: const Text('حفظ')),
          ],
        ),
      ),
    );
    name.dispose(); url.dispose();
    if (added == null) return;
    setState(() {
      if (existing == null) {
        _custom.add(added);
      } else {
        final index = _custom.indexOf(existing);
        if (index >= 0) _custom[index] = added;
      }
    });
    await _save();
  }

  Future<void> _move(_FootballSource source, int delta) async {
    final index = _custom.indexOf(source);
    final next = index + delta;
    if (index < 0 || next < 0 || next >= _custom.length) return;
    setState(() {
      final item = _custom.removeAt(index);
      _custom.insert(next, item);
    });
    await _save();
  }

  Future<void> _open(_FootballSource source) async {
    final uri = Uri.tryParse(source.url);
    if (uri == null) return;
    if (source.official) {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح الموقع الرسمي')));
      }
    } else if (mounted) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) =>
        UniversalMediaPlayerPage(initialUrl: source.url, title: source.name)));
    }
  }

  Future<void> _delete(_FootballSource source) async {
    setState(() => _custom.remove(source));
    await _save();
  }

  Widget _heading(String title, String subtitle, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 20, 0, 10),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 13)),
      ])),
      if (action != null) action,
    ]),
  );

  Widget _card(_FootballSource source, {bool removable = false}) => SizedBox(
    width: 245,
    child: Card(
      color: const Color(0xFF17152A),
      child: Focus(
        child: Builder(builder: (ctx) {
          final focused = Focus.of(ctx).hasFocus;
          return Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
              border: Border.all(color: focused ? const Color(0xFFE8C477) : Colors.white12, width: focused ? 2.5 : 1)),
            child: InkWell(
              autofocus: source.name == 'beIN SPORTS' && source.official,
              onTap: () => _open(source),
              child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(source.official ? Icons.verified_rounded : Icons.link_rounded,
                    color: source.official ? const Color(0xFFE8C477) : const Color(0xFF9D8BFF)),
                  const Spacer(),
                  if (removable) ...[
                    IconButton(tooltip: 'تعديل المصدر', onPressed: () => _edit(source),
                      icon: const Icon(Icons.edit_outlined, color: Colors.white70)),
                    IconButton(tooltip: 'نقل للأعلى', onPressed: () => _move(source, -1),
                      icon: const Icon(Icons.arrow_upward_rounded, color: Colors.white70)),
                    IconButton(tooltip: 'نقل للأسفل', onPressed: () => _move(source, 1),
                      icon: const Icon(Icons.arrow_downward_rounded, color: Colors.white70)),
                    IconButton(tooltip: 'حذف المصدر', onPressed: () => _delete(source),
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent)),
                  ],
                ]),
                const SizedBox(height: 8),
                Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text(source.description, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
                const Spacer(),
                const Row(children: [
                  Text('فتح المصدر', style: TextStyle(color: Color(0xFFE8C477), fontWeight: FontWeight.bold)),
                  SizedBox(width: 6), Icon(Icons.open_in_new, color: Color(0xFFE8C477), size: 16),
                ]),
              ])),
            ),
          );
        }),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: const Color(0xFF090815),
      appBar: AppBar(
        backgroundColor: const Color(0xFF100D20),
        title: const Text('عالم كرة القدم'),
        actions: [IconButton(tooltip: 'النتائج والمواعيد', autofocus: true,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MatchCenterPage())),
          icon: const Icon(Icons.scoreboard_rounded)), const SizedBox(width: 12)],
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        children: [
          Container(padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(colors: [Color(0xFF155C48), Color(0xFF17253A), Color(0xFF25163B)]),
              border: Border.all(color: const Color(0x5576D5AE))),
            child: Row(children: [
              const Icon(Icons.sports_soccer_rounded, color: Color(0xFFE8C477), size: 56),
              const SizedBox(width: 18),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('كل الكرة.. بمكان واحد', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
                SizedBox(height: 6),
                Text('نتائج ومواعيد ومصادر رسمية ومصادرك الخاصة', style: TextStyle(color: Colors.white70, fontSize: 14)),
              ])),
              Wrap(spacing: 8, children: [
                FilledButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MatchCenterPage())),
                  icon: const Icon(Icons.scoreboard), label: const Text('النتائج')),
                OutlinedButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FootballNewsPage())),
                  icon: const Icon(Icons.article_outlined), label: const Text('أخبار الكرة')),
              ]),
            ])),
          _heading('المصادر الرسمية', 'افتح الخدمة الرسمية وتحقق من حقوق البث والاشتراك'),
          SizedBox(height: 170, child: ListView(scrollDirection: Axis.horizontal,
            children: _official.map((s) => _card(s)).toList())),
          _heading('مصادري الخاصة', 'تُحفظ على هذا التلفزيون ويمكنك حذفها لاحقاً',
            action: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: const Text('إضافة مصدر'))),
          if (_custom.isEmpty)
            Container(padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: const Color(0xFF151326), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
              child: const Text('ما أضفت مصادر بعد. اضغط «إضافة مصدر» لحفظ رابط قناتك أو خدمتك.', style: TextStyle(color: Colors.white70)))
          else
            SizedBox(height: 170, child: ListView(scrollDirection: Axis.horizontal,
              children: _custom.map((s) => _card(s, removable: true)).toList())),
          const Padding(padding: EdgeInsets.only(top: 18),
            child: Text('المصادر الرسمية تفتح عبر موقعها أو تطبيقها. الروابط المخصصة تُفتح بالمشغّل الشامل إذا كان نوعها مدعوماً؛ الروابط المحمية باشتراك أو DRM تحتاج الخدمة الرسمية.',
              style: TextStyle(color: Colors.white38, fontSize: 11))),
        ],
      ),
    ),
  );
}

class _FootballSource {
  const _FootballSource(this.name, this.url, this.description, {this.official = false});
  final String name, url, description;
  final bool official;
  Map<String, dynamic> toJson() => {'name': name, 'url': url, 'description': description};
  factory _FootballSource.fromJson(Map<String, dynamic> j) => _FootballSource(
    (j['name'] ?? 'مصدر').toString(), (j['url'] ?? '').toString(),
    (j['description'] ?? 'مصدر مخصص').toString());
}
