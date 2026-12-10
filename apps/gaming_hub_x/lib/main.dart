import 'dart:convert';
import 'package:device_apps/device_apps.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const GamingHubApp());

const bg = Color(0xFF080D18), panel = Color(0xFF111B2D), neon = Color(0xFF35D7FF), lime = Color(0xFF9BFF75);

class GamingHubApp extends StatelessWidget {
  const GamingHubApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Gaming Hub X',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(primary: neon, secondary: lime, surface: panel),
      textTheme: GoogleFonts.cairoTextTheme(ThemeData.dark().textTheme),
      useMaterial3: true,
    ),
    home: const HubHome(),
  );
}

class HubHome extends StatefulWidget {
  const HubHome({super.key});
  @override
  State<HubHome> createState() => _HubHomeState();
}

class _HubHomeState extends State<HubHome> {
  int tab = 0;
  List<Application> apps = [];
  bool loading = false, testing = false;
  String ping = '—', jitter = '—', networkMessage = 'لم يتم الفحص بعد';
  int? fps;
  String tablet = 'متوازن';
  final List<Map<String, dynamic>> combos = [];
  final List<String> draftCombo = [];
  bool practicingCombo = false;
  bool cancelPractice = false;
  int practiceStep = -1;
  int comboIntervalMs = 850;
  int comboCountdown = 3;
  String comboHero = 'نولان';

  @override
  void initState() { super.initState(); _loadPrefs(); _loadApps(); _loadCombos(); }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() { fps = p.getInt('fps'); tablet = p.getString('tablet') ?? 'متوازن'; });
  }

  Future<void> _loadApps() async {
    setState(() => loading = true);
    try {
      final result = await DeviceApps.getInstalledApplications(
        includeAppIcons: true, onlyAppsWithLaunchIntent: true, includeSystemApps: false);
      result.sort((a, b) => a.appName.toLowerCase().compareTo(b.appName.toLowerCase()));
      if (mounted) setState(() => apps = result);
    } catch (_) { if (mounted) _toast('تعذر قراءة التطبيقات'); }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _measure() async {
    setState(() { testing = true; networkMessage = 'جارٍ اختبار استجابة المواقع…'; });
    final values = <int>[];
    for (final url in ['https://www.google.com/generate_204','https://www.cloudflare.com/cdn-cgi/trace','https://www.microsoft.com']) {
      try {
        final watch = Stopwatch()..start();
        await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
        watch.stop(); values.add(watch.elapsedMilliseconds);
      } catch (_) {}
    }
    if (!mounted) return;
    if (values.isEmpty) {
      setState(() { ping = '—'; jitter = '—'; networkMessage = 'تعذر الوصول إلى خوادم الاختبار'; testing = false; });
      return;
    }
    final avg = values.reduce((a,b) => a+b) ~/ values.length;
    final spread = values.reduce((a,b) => a>b?a:b) - values.reduce((a,b) => a<b?a:b);
    setState(() {
      ping = '$avg ms'; jitter = '$spread ms';
      networkMessage = 'قياس HTTP تقريبي، وليس Ping سيرفر اللعبة أو ICMP';
      testing = false;
    });
  }

  Future<void> _setFps(int v) async {
    final p = await SharedPreferences.getInstance(); await p.setInt('fps', v);
    if (mounted) setState(() => fps = v);
  }
  Future<void> _setTablet(String v) async {
    final p = await SharedPreferences.getInstance(); await p.setString('tablet', v);
    if (mounted) setState(() => tablet = v);
  }

  Future<void> _loadCombos() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('saved_combos');
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as List;
      if (mounted) setState(() { combos..clear()..addAll(decoded.map((e) => Map<String, dynamic>.from(e as Map))); });
    } catch (_) {}
  }
  Future<void> _saveCombos() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('saved_combos', jsonEncode(combos));
  }
  Future<void> _saveDraftCombo() async {
    if (draftCombo.isEmpty) { _toast('سجّل خطوات الكومبو أولاً'); return; }
    final controller = TextEditingController(text: comboHero);
    final nameController = TextEditingController(text: 'كومبو ' + comboHero);
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      backgroundColor: panel, title: const Text('حفظ الكومبو'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: controller, decoration: const InputDecoration(labelText: 'اسم البطل')),
        TextField(controller: nameController, decoration: const InputDecoration(labelText: 'اسم الحركة')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
      ],
    ));
    if (ok != true) return;
    setState(() {
      combos.add({'hero': controller.text.trim().isEmpty ? 'بدون اسم' : controller.text.trim(),
        'name': nameController.text.trim().isEmpty ? 'كومبو جديد' : nameController.text.trim(),
        'steps': List<String>.from(draftCombo)});
      draftCombo.clear();
    });
    await _saveCombos();
    if (mounted) _toast('انحفظ الكومبو داخل Gaming Hub X');
  }
  Future<void> _practiceCombo(List<dynamic> steps) async {
    if (practicingCombo || steps.isEmpty) return;
    setState(() { practicingCombo = true; cancelPractice = false; practiceStep = -1; });
    for (var n = comboCountdown; n > 0; n--) {
      if (!mounted || cancelPractice) break;
      _toast('يبدأ التدريب بعد $n');
      await Future.delayed(const Duration(seconds: 1));
    }
    for (var i = 0; i < steps.length && mounted && !cancelPractice; i++) {
      setState(() => practiceStep = i);
      _toast('الخطوة ${i + 1} من ${steps.length}: ${steps[i]}');
      await Future.delayed(Duration(milliseconds: comboIntervalMs));
    }
    if (!mounted) return;
    final stopped = cancelPractice;
    setState(() { practicingCombo = false; cancelPractice = false; practiceStep = -1; });
    _toast(stopped ? 'تم إيقاف التدريب' : 'انتهى التدريب — نفّذ التسلسل يدوياً داخل اللعبة');
  }
  void _stopComboPractice() {
    if (practicingCombo) setState(() => cancelPractice = true);
  }
  Future<void> _renameCombo(int index) async {
    final controller = TextEditingController(text: combos[index]['name'].toString());
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      backgroundColor: panel, title: const Text('تعديل اسم الكومبو'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'الاسم الجديد')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ'))],
    ));
    if (result == null || result.isEmpty) return;
    setState(() => combos[index]['name'] = result);
    await _saveCombos();
  }
  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future<void> _url(String s) async {
    if (!await launchUrl(Uri.parse(s), mode: LaunchMode.externalApplication) && mounted) _toast('تعذر فتح الرابط');
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_home(), _games(), _performance(), _vpn(), _combosPage()];
    return Scaffold(
      body: SafeArea(child: Column(children: [_header(), Expanded(child: IndexedStack(index: tab, children: pages))])),
      bottomNavigationBar: NavigationBar(
        backgroundColor: panel, selectedIndex: tab, indicatorColor: neon.withValues(alpha: .16),
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.space_dashboard), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.sports_esports), label: 'ألعابي'),
          NavigationDestination(icon: Icon(Icons.speed), label: 'الأداء'),
          NavigationDestination(icon: Icon(Icons.shield), label: 'VPN'),
          NavigationDestination(icon: Icon(Icons.bolt), label: 'كومبو'),
        ]),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
    child: Row(children: [
      Container(width: 42, height: 42, decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [neon, Color(0xFF5267FF)]), borderRadius: BorderRadius.circular(14)),
        child: const Icon(Icons.bolt, color: bg, size: 28)),
      const SizedBox(width: 11),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('GAMING HUB X', style: GoogleFonts.orbitron(fontWeight: FontWeight.w800, letterSpacing: 1)),
        const Text('مركز الألعاب والأداء', style: TextStyle(color: Colors.white54, fontSize: 11)),
      ])),
      const Icon(Icons.circle, color: lime, size: 9), const SizedBox(width: 6),
      const Text('جاهز', style: TextStyle(color: lime, fontSize: 12)),
    ]));

  Widget _home() => ListView(padding: const EdgeInsets.all(16), children: [
    Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(colors: [Color(0xFF173C58), Color(0xFF17152D)]),
      border: Border.all(color: neon.withValues(alpha: .25))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('ارفع جاهزية لعبك', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6), const Text('ألعابك واتصالك وملفات الأداء بمكان واحد'),
        const SizedBox(height: 18),
        Row(children: [Expanded(child: _metric('استجابة HTTP', ping)), const SizedBox(width: 10), Expanded(child: _metric('التذبذب', jitter))]),
        const SizedBox(height: 8), Text(networkMessage, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: testing ? null : _measure, icon: const Icon(Icons.radar), label: Text(testing ? 'جارٍ الفحص' : 'اختبر اتصالك')),
      ])),
    const SizedBox(height: 20), _heading('مركز التحكم'),
    GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2,
      crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.45, children: [
        _tile('مكتبة الألعاب', apps.length.toString() + ' تطبيق', Icons.sports_esports, () => setState(() => tab = 1)),
        _tile('ملف FPS', fps == null ? 'غير محدد' : fps.toString() + ' FPS', Icons.speed, () => setState(() => tab = 2)),
        _tile('منظور Tablet', tablet, Icons.tablet_android, () => setState(() => tab = 2)),
        _tile('مركز VPN', 'اتصال خاص', Icons.shield, () => setState(() => tab = 3)),
        _tile('مدرب الكومبو', combos.length.toString() + ' تسلسل محفوظ', Icons.bolt, () => setState(() => tab = 4)),
      ]),
    const SizedBox(height: 18), _heading('تنبيه'),
    _note('لا نفرض FPS أو مجال رؤية غير مدعوم. الخيارات تحفظ كتفضيلات وتعمل فقط ضمن ما تسمح به اللعبة والجهاز.'),
  ]);

  Widget _games() => Column(children: [
    Padding(padding: const EdgeInsets.all(16), child: Row(children: [
      const Expanded(child: Text('الألعاب والتطبيقات المثبتة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
      IconButton(onPressed: _loadApps, icon: const Icon(Icons.refresh)),
    ])),
    Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
      apps.isEmpty ? Center(child: TextButton(onPressed: _loadApps, child: const Text('إعادة فحص التطبيقات'))) :
      ListView.builder(itemCount: apps.length, itemBuilder: (context, i) {
        final app = apps[i];
        return Card(color: panel, margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          child: ListTile(
            leading: app is ApplicationWithIcon ? Image.memory(app.icon, width: 42, height: 42) : const Icon(Icons.apps),
            title: Text(app.appName, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(app.packageName, style: const TextStyle(fontSize: 10)),
            trailing: IconButton(icon: const Icon(Icons.play_arrow, color: neon), onPressed: () async {
              final ok = await DeviceApps.openApp(app.packageName);
              if (!ok && mounted) _toast('تعذر تشغيل التطبيق');
            })));
      })),
  ]);

  Widget _performance() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('ملفات FPS'), _note('ملفات هدف وتذكير فقط. اختر أعلى معدل تدعمه الشاشة واللعبة رسمياً.'),
    ...[60, 90, 120].map((v) => _choice(v.toString() + ' FPS', v == 60 ? 'توافق أوسع' : 'للأجهزة والألعاب الداعمة', fps == v, () => _setFps(v))),
    const SizedBox(height: 18), _heading('ملفات Tablet View'),
    _note('إعدادات مرجعية للتخطيط ونسبة العرض؛ لا تغيّر FOV اللعبة ولا تتجاوز حمايتها.'),
    ...['متوازن', 'عريض', 'لوحي'].map((v) => _choice(v, 'ملف تخطيط مرجعي', tablet == v, () => _setTablet(v))),
    const SizedBox(height: 14), _note('قراءات FPS الفعلية وحرارة المعالج تحتاج واجهات Android خاصة؛ لن نعرض أرقاماً وهمية.'),
  ]);

  Widget _vpn() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('مركز VPN المجاني'),
    _note('روابط رسمية لمزودين لديهم خطط مجانية. التثبيت والاتصال يتمان عبر تطبيق المزود وموافقة Android. لا نملك خوادم خاصة ولا نضمن خفض Ping.'),
    _provider('Proton VPN', 'خطة مجانية ببيانات غير محدودة، مع قيود اختيار المواقع', 'https://protonvpn.com/free-vpn'),
    _provider('Windscribe', 'خطة مجانية بحد بيانات شهري', 'https://windscribe.com/upgrade'),
    _provider('PrivadoVPN', 'خطة مجانية محدودة البيانات', 'https://privadovpn.com/'),
    _provider('hide.me', 'خطة مجانية حسب الشروط الحالية', 'https://hide.me/en/pricing'),
    _note('قارن الاتصال مع VPN وبدونه؛ افصله إذا زاد التأخير.'),
  ]);


  Widget _combosPage() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('مسجل ومدرب الكومبو'),
    _note('سجّل ترتيب المهارات واحفظه باسم البطل مثل نولان. أثناء التدريب يعرض الخطوات بالتوقيت لتنفذها بنفسك داخل Mobile Legends. لا يضغط أزرار اللعبة تلقائياً ولا يحقن لمساً داخلها حتى لا يعرّض حسابك للحظر.'),
    TextField(decoration: const InputDecoration(labelText: 'اسم البطل', hintText: 'مثلاً: نولان'), onChanged: (v) => comboHero = v),
    const SizedBox(height: 14),
    _heading('إعدادات التدريب'),
    Text('الفاصل بين الخطوات: ${(comboIntervalMs / 1000).toStringAsFixed(2)} ثانية'),
    Slider(value: comboIntervalMs.toDouble(), min: 300, max: 2000, divisions: 17,
      label: '${(comboIntervalMs / 1000).toStringAsFixed(2)} ث',
      onChanged: practicingCombo ? null : (v) => setState(() => comboIntervalMs = v.round())),
    Row(children: [const Text('العد التنازلي'), const Spacer(),
      DropdownButton<int>(value: comboCountdown, items: [0, 3, 5, 10].map((v) => DropdownMenuItem(value: v, child: Text(v == 0 ? 'بدون' : '$v ثوانٍ'))).toList(),
        onChanged: practicingCombo ? null : (v) { if (v != null) setState(() => comboCountdown = v); })]),
    const SizedBox(height: 8),
    const Text('اضغط المهارات بالترتيب لتسجيل الكومبو', style: TextStyle(fontWeight: FontWeight.bold)),
    const SizedBox(height: 10),
    Wrap(spacing: 9, runSpacing: 9, children: [
      for (final skill in ['مهارة 1', 'مهارة 2', 'مهارة 3', 'هجوم عادي', 'تعويذة', 'وميض'])
        ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(skill),
          onPressed: () => setState(() => draftCombo.add(skill))),
    ]),
    const SizedBox(height: 12),
    Container(width: double.infinity, padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('التسلسل المسجّل', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (draftCombo.isEmpty) const Text('ما سجلت أي خطوة بعد', style: TextStyle(color: Colors.white54)),
        if (draftCombo.isNotEmpty) Wrap(spacing: 6, children: [
          for (var i = 0; i < draftCombo.length; i++)
            Chip(label: Text((i + 1).toString() + '. ' + draftCombo[i]),
              onDeleted: () => setState(() => draftCombo.removeAt(i))),
        ]),
        Row(children: [
          TextButton.icon(onPressed: draftCombo.isEmpty ? null : () => setState(() => draftCombo.clear()),
            icon: const Icon(Icons.delete_outline), label: const Text('مسح')),
          const Spacer(),
          FilledButton.icon(onPressed: _saveDraftCombo, icon: const Icon(Icons.save), label: const Text('حفظ')),
        ]),
      ]),
    ),
    const SizedBox(height: 20),
    _heading('كومبوهاتك المحفوظة'),
    if (combos.isEmpty) _note('بعد تسجيل أول كومبو راح يظهر هنا وتكدر تتدرب عليه بأي وقت.'),
    for (var i = 0; i < combos.length; i++)
      Card(color: panel, child: ListTile(
        title: Text(combos[i]['hero'].toString() + ' — ' + combos[i]['name'].toString()),
        subtitle: Text((combos[i]['steps'] as List).join(' ← '), maxLines: 2),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'practice') await _practiceCombo(combos[i]['steps'] as List);
            if (v == 'rename') await _renameCombo(i);
            if (v == 'delete') { setState(() => combos.removeAt(i)); await _saveCombos(); }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'practice', child: Text('تدريب')),
            PopupMenuItem(value: 'rename', child: Text('تعديل الاسم')),
            PopupMenuItem(value: 'delete', child: Text('حذف')),
          ],
        ),
      )),
    if (practicingCombo) Card(color: const Color(0xFF183448), child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
      Text(practiceStep < 0 ? 'استعد...' : 'الخطوة ${practiceStep + 1} من التدريب', style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _stopComboPractice, icon: const Icon(Icons.stop), label: const Text('إيقاف التدريب')),
    ]))),
  ]);

  Widget _provider(String name, String desc, String url) => Card(color: panel, child: ListTile(
    leading: const CircleAvatar(backgroundColor: Color(0xFF20364A), child: Icon(Icons.shield_outlined, color: neon)),
    title: Text(name), subtitle: Text(desc, style: const TextStyle(fontSize: 11)),
    trailing: const Icon(Icons.open_in_new, color: neon), onTap: () => _url(url)));

  Widget _metric(String label, String value) => Container(padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(15)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10)),
    ]));

  Widget _tile(String title, String sub, IconData icon, VoidCallback action) => InkWell(
    onTap: action, borderRadius: BorderRadius.circular(18),
    child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(
      color: panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Icon(icon, color: neon, size: 24), Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(sub, style: const TextStyle(fontSize: 10, color: Colors.white54)),
      ])));

  Widget _choice(String title, String sub, bool selected, VoidCallback action) => Card(
    color: selected ? const Color(0xFF183448) : panel,
    child: ListTile(leading: Icon(selected ? Icons.check_circle : Icons.circle_outlined, color: selected ? lime : Colors.white38),
      title: Text(title), subtitle: Text(sub, style: const TextStyle(fontSize: 11)), onTap: action));

  Widget _heading(String s) => Padding(padding: const EdgeInsets.only(bottom: 10),
    child: Text(s, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)));

  Widget _note(String s) => Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: Colors.white10)),
    child: Text(s, style: const TextStyle(color: Colors.white70, height: 1.5, fontSize: 12)));
}
