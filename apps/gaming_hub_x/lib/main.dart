import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:device_apps/device_apps.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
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
  final Set<String> favoritePackages = <String>{};
  String gameQuery = '';
  bool showFavoritesOnly = false;
  bool sortByRecent = false;
  final Map<String, int> recentLaunches = <String, int>{};
  final Stopwatch sessionWatch = Stopwatch();
  Timer? sessionTicker;
  String sessionElapsed = '00:00';
  final List<Map<String, String>> sessionLogs = [];
  final Map<String, String> gameNotes = <String, String>{};
  final List<Map<String, String>> newsItems = <Map<String, String>>[];
  final List<Map<String, String>> savedLineups = <Map<String, String>>[];
  final List<Map<String, String>> savedDrafts = <Map<String, String>>[];
  final TextEditingController draftEnemyController = TextEditingController();
  final TextEditingController draftBansController = TextEditingController();
  final TextEditingController draftPicksController = TextEditingController();
  final TextEditingController draftNotesController = TextEditingController();
  final List<Map<String, String>> matchLogs = [];
  final Set<String> completedGoals = <String>{};
  final List<String> dailyGoals = const ['تدريب كومبو 10 دقائق','مراجعة Build بطل','لعب مباراة بتركيز','مراجعة أخطاء آخر مباراة'];
  Timer? objectiveTicker;
  int objectiveSeconds = 0;
  String objectiveName = 'Lord';
  bool objectiveRunning = false;
  String adminPin = '';
  final ImagePicker newsPicker = ImagePicker();
  String? selectedNewsMediaPath;
  String selectedNewsMediaType = '';
  String formation = '1-3-1';
  final TextEditingController expController = TextEditingController();
  final TextEditingController jungleController = TextEditingController();
  final TextEditingController midController = TextEditingController();
  final TextEditingController goldController = TextEditingController();
  final TextEditingController roamController = TextEditingController();
  final TextEditingController tacticController = TextEditingController();
  final TextEditingController buildController = TextEditingController();
  final TextEditingController counterController = TextEditingController();
  final List<Map<String, String>> tournaments = [];
  final List<Map<String, String>> networkHistory = [];
  String selectedTheme = 'نيون أزرق';
  String counterEnemy = 'قاتل';
  final TextEditingController tournamentController = TextEditingController();


  @override
  void initState() { super.initState(); _loadPrefs(); _loadApps(); _loadCombos(); }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) setState(() { fps = p.getInt('fps'); tablet = p.getString('tablet') ?? 'متوازن'; favoritePackages.addAll(p.getStringList('favorite_packages') ?? const <String>[]);
      final recent = p.getString('recent_launches');
      if (recent != null) { try { recentLaunches.addAll(Map<String, int>.from(jsonDecode(recent) as Map)); } catch (_) {} }
      final notes = p.getString('game_notes');
      if (notes != null) { try { gameNotes.addAll(Map<String, String>.from(jsonDecode(notes) as Map)); } catch (_) {} }
      final sessions = p.getString('game_session_logs');
      if (sessions != null) { try { sessionLogs.addAll((jsonDecode(sessions) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      adminPin = p.getString('owner_news_pin') ?? '';
      final cups = p.getString('tournament_records');
      if (cups != null) { try { tournaments.addAll((jsonDecode(cups) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      final net = p.getString('network_history');
      if (net != null) { try { networkHistory.addAll((jsonDecode(net) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      selectedTheme = p.getString('selected_theme') ?? 'نيون أزرق';
      final news = p.getString('owner_news_items');
      if (news != null) { try { newsItems.addAll((jsonDecode(news) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      final lineups = p.getString('saved_lineups');
      if (lineups != null) { try { savedLineups.addAll((jsonDecode(lineups) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      final drafts = p.getString('saved_draft_plans');
      if (drafts != null) { try { savedDrafts.addAll((jsonDecode(drafts) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      final matches = p.getString('match_logs');
      if (matches != null) { try { matchLogs.addAll((jsonDecode(matches) as List).map((e) => Map<String, String>.from(e as Map))); } catch (_) {} }
      completedGoals.addAll(p.getStringList('completed_daily_goals') ?? const <String>[]);
    });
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

  Future<void> _toggleFavorite(String packageName) async {
    setState(() {
      if (!favoritePackages.add(packageName)) favoritePackages.remove(packageName);
    });
    final p = await SharedPreferences.getInstance();
    await p.setStringList('favorite_packages', favoritePackages.toList());
  }

  Future<void> _launchGame(Application app) async {
    final ok = await DeviceApps.openApp(app.packageName);
    if (!ok) { if (mounted) _toast('تعذر تشغيل التطبيق'); return; }
    recentLaunches[app.packageName] = DateTime.now().millisecondsSinceEpoch;
    final p = await SharedPreferences.getInstance();
    await p.setString('recent_launches', jsonEncode(recentLaunches));
    if (mounted) setState(() {});
  }

  Future<void> _editGameNote(Application app) async {
    final controller = TextEditingController(text: gameNotes[app.packageName] ?? '');
    final result = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      backgroundColor: panel,
      title: Text('ملاحظات ${app.appName}'),
      content: TextField(controller: controller, minLines: 3, maxLines: 7,
        decoration: const InputDecoration(hintText: 'اكتب إعداداتك أو ملاحظاتك لهذه اللعبة')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ')),
      ],
    ));
    if (result == null) return;
    if (result.isEmpty) { gameNotes.remove(app.packageName); } else { gameNotes[app.packageName] = result; }
    final p = await SharedPreferences.getInstance();
    await p.setString('game_notes', jsonEncode(gameNotes));
    if (mounted) setState(() => _toast('تم حفظ ملاحظات اللعبة محلياً'));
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
      networkHistory.insert(0, {'date': DateTime.now().toLocal().toString().substring(0, 16), 'avg': '$avg ms', 'spread': '$spread ms'});
      if (networkHistory.length > 20) networkHistory.removeRange(20, networkHistory.length);
      SharedPreferences.getInstance().then((p) => p.setString('network_history', jsonEncode(networkHistory)));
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
    if (!stopped) {
      final combo = combos.firstWhere((c) => identical(c['steps'], steps) || (c['steps'] as List).join('|') == steps.join('|'), orElse: () => <String, dynamic>{});
      if (combo.isNotEmpty) { combo['practice_count'] = ((combo['practice_count'] as int?) ?? 0) + 1; await _saveCombos(); }
    }
    setState(() { practicingCombo = false; cancelPractice = false; practiceStep = -1; });
    _toast(stopped ? 'تم إيقاف التدريب' : 'انتهى التدريب — سجّل جولة إتقانك التالية داخل اللعبة');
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
    final pages = [_home(), _games(), _performance(), _vpn(), _combosPage(), _featuresPage(), _newsPage(), _analysisPage(), _matchStatsPage(), _tournamentsPage(), _counterPickPage(), _objectivesPage(), _settingsPage()];
    final accent = selectedTheme == 'بنفسجي' ? const Color(0xFFB58CFF)
        : selectedTheme == 'أخضر' ? const Color(0xFF8DFF9B)
        : selectedTheme == 'أحمر' ? const Color(0xFFFF7777) : neon;
    return Theme(
      data: Theme.of(context).copyWith(colorScheme: ColorScheme.dark(primary: accent, secondary: lime, surface: panel)),
      child: Scaffold(
      body: SafeArea(child: Column(children: [_header(), Expanded(child: IndexedStack(index: tab, children: pages))])),
      bottomNavigationBar: Container(
        height: 76, decoration: BoxDecoration(color: panel,
          border: Border(top: BorderSide(color: neon.withValues(alpha: .12)))),
        child: SingleChildScrollView(scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
          child: Row(children: [
            _navButton(0, Icons.space_dashboard, 'الرئيسية'),
            _navButton(1, Icons.sports_esports, 'ألعابي'),
            _navButton(2, Icons.speed, 'الأداء'),
            _navButton(3, Icons.shield, 'VPN'),
            _navButton(4, Icons.bolt, 'كومبو'),
            _navButton(5, Icons.grid_view, 'أدوات'),
            _navButton(6, Icons.campaign, 'أخبار'),
            _navButton(7, Icons.analytics, 'تحليل'),
            _navButton(8, Icons.query_stats, 'إحصائياتي'),
            _navButton(9, Icons.emoji_events, 'بطولات'),
            _navButton(10, Icons.psychology, 'Counter'),
            _navButton(11, Icons.timer, 'الأهداف'),
            _navButton(12, Icons.palette, 'الثيمات'),
          ]))),

      ),
    );
  }

  Widget _navButton(int index, IconData icon, String label) {
    final selected = tab == index;
    return InkWell(
      onTap: () => setState(() => tab = index),
      borderRadius: BorderRadius.circular(15),
      child: Container(width: 72, margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(color: selected ? neon.withValues(alpha: .13) : Colors.transparent,
          borderRadius: BorderRadius.circular(15)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: selected ? neon : Colors.white60, size: 21),
          const SizedBox(height: 3),
          Text(label, maxLines: 1, style: TextStyle(fontSize: 10,
            color: selected ? neon : Colors.white60, fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
        ])));
  }

  Widget _header() => Container(
    margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
        colors: [Color(0xFF173B55), Color(0xFF171A36), Color(0xFF101827)]),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: neon.withValues(alpha: .28)),
      boxShadow: [BoxShadow(color: neon.withValues(alpha: .08), blurRadius: 18, spreadRadius: 1)],
    ),
    child: Row(children: [
      Container(width: 46, height: 46, decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [neon, Color(0xFF7C68FF), lime]),
        borderRadius: BorderRadius.circular(15)),
        child: const Icon(Icons.bolt, color: bg, size: 30)),
      const SizedBox(width: 11),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('GAMING HUB X', style: GoogleFonts.orbitron(fontWeight: FontWeight.w900, letterSpacing: 1.1)),
        const Text('ALFREDO EDITION • مركز الألعاب', style: TextStyle(color: neon, fontSize: 9, letterSpacing: .5)),
      ])),
      Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(color: lime.withValues(alpha: .10), borderRadius: BorderRadius.circular(20)),
        child: const Row(children: [Icon(Icons.circle, color: lime, size: 7), SizedBox(width: 5),
          Text('جاهز', style: TextStyle(color: lime, fontSize: 11, fontWeight: FontWeight.bold))])),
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
    const SizedBox(height: 14),
    GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2,
      crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 1.5, children: [
        _tile('آخر الأخبار', newsItems.length.toString() + ' خبر', Icons.campaign, () => setState(() => tab = 6)),
        _tile('تحليل التشكيلة', 'خطة الأبطال والأدوار', Icons.analytics, () => setState(() => tab = 7)),
      ]),
    const SizedBox(height: 18), _heading('تنبيه'),
    _note('لا نفرض FPS أو مجال رؤية غير مدعوم. الخيارات تحفظ كتفضيلات وتعمل فقط ضمن ما تسمح به اللعبة والجهاز.'),
  ]);

  Widget _games() {
    final filtered = apps.where((app) {
      final q = gameQuery.trim().toLowerCase();
      final matches = q.isEmpty || app.appName.toLowerCase().contains(q) || app.packageName.toLowerCase().contains(q);
      return matches && (!showFavoritesOnly || favoritePackages.contains(app.packageName));
    }).toList();
    if (sortByRecent) {
      filtered.sort((a, b) => (recentLaunches[b.packageName] ?? 0)
          .compareTo(recentLaunches[a.packageName] ?? 0));
    }
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Column(children: [
        Row(children: [
          const Expanded(child: Text('الألعاب والتطبيقات المثبتة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
          IconButton(onPressed: _loadApps, tooltip: 'تحديث القائمة', icon: const Icon(Icons.refresh)),
        ]),
        TextField(onChanged: (value) => setState(() => gameQuery = value), decoration: InputDecoration(
          hintText: 'ابحث عن لعبة أو تطبيق…', prefixIcon: const Icon(Icons.search),
          suffixIcon: gameQuery.isEmpty ? null : IconButton(onPressed: () => setState(() => gameQuery = ''), icon: const Icon(Icons.close)))),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          FilterChip(selected: showFavoritesOnly, avatar: const Icon(Icons.star, size: 17),
            label: const Text('المفضلة فقط'),
            onSelected: (value) => setState(() => showFavoritesOnly = value)),
          FilterChip(selected: sortByRecent, avatar: const Icon(Icons.history, size: 17),
            label: const Text('الأخيرة'),
            onSelected: (value) => setState(() => sortByRecent = value)),
        ]),
      ])),
      Expanded(child: loading ? const Center(child: CircularProgressIndicator()) :
        apps.isEmpty ? Center(child: TextButton(onPressed: _loadApps, child: const Text('إعادة فحص التطبيقات'))) :
        filtered.isEmpty ? const Center(child: Text('ماكو نتائج مطابقة للبحث')) :
        ListView.builder(itemCount: filtered.length, itemBuilder: (context, i) {
          final app = filtered[i];
          final favorite = favoritePackages.contains(app.packageName);
          return Card(color: panel, margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5), child: ListTile(
            leading: app is ApplicationWithIcon ? Image.memory(app.icon, width: 42, height: 42) : const Icon(Icons.apps),
            title: Text(app.appName, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(app.packageName, style: const TextStyle(fontSize: 10)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'ملاحظات اللعبة', icon: const Icon(Icons.edit_note, color: Colors.white70), onPressed: () => _editGameNote(app)),
              IconButton(tooltip: favorite ? 'إزالة من المفضلة' : 'إضافة للمفضلة',
                icon: Icon(favorite ? Icons.star : Icons.star_border, color: favorite ? lime : Colors.white54),
                onPressed: () => _toggleFavorite(app.packageName)),
              IconButton(tooltip: 'تشغيل اللعبة', icon: const Icon(Icons.play_arrow, color: neon), onPressed: () => _launchGame(app)),
            ]),
          ));
        })),
    ]);
  }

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
    Row(children: [
      Expanded(child: _heading('كومبوهاتك المحفوظة')),
      IconButton(tooltip: 'استيراد JSON', onPressed: _importCombos, icon: const Icon(Icons.file_download_outlined)),
      IconButton(tooltip: 'تصدير JSON', onPressed: combos.isEmpty ? null : _exportCombos, icon: const Icon(Icons.ios_share)),
    ]),
    if (combos.isEmpty) _note('بعد تسجيل أول كومبو راح يظهر هنا وتكدر تتدرب عليه بأي وقت.'),
    for (var i = 0; i < combos.length; i++)
      Card(color: panel, child: ListTile(
        title: Text(combos[i]['hero'].toString() + ' — ' + combos[i]['name'].toString()),
        subtitle: Text('${(combos[i]['steps'] as List).join(' ← ')}\\nجولات التدريب المكتملة: ${combos[i]['practice_count'] ?? 0}', maxLines: 3),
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



  Widget _newsPage() => ListView(padding: const EdgeInsets.all(16), children: [
    Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(colors: [Color(0xFF173C58), Color(0xFF24163E)]),
      border: Border.all(color: neon.withValues(alpha: .3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('GAMING INTEL', style: TextStyle(color: neon, letterSpacing: 2, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('آخر أخبار الألعاب', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900)),
        const Text('إعلانات وتحديثات Gaming Hub X', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _ownerPublishNews, icon: const Icon(Icons.edit), label: const Text('لوحة نشر الفريدو')),
      ])),
    const SizedBox(height: 14),
    if (newsItems.isEmpty) _note('لا توجد أخبار منشورة بعد. النشر متاح لصاحب التطبيق عبر لوحة الفريدو.'),
    ...newsItems.reversed.map((item) => Card(color: panel, child: Padding(
      padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Icon(Icons.verified, color: lime, size: 17), const SizedBox(width: 6),
          const Text('إعلان رسمي من الفريدو', style: TextStyle(color: lime, fontSize: 11, fontWeight: FontWeight.bold)),
          const Spacer(), Text(item['date'] ?? '', style: const TextStyle(color: Colors.white38, fontSize: 10))]),
        const SizedBox(height: 9),
        Text(item['title'] ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6), Text(item['body'] ?? '', style: const TextStyle(height: 1.5, color: Colors.white70)),
        if ((item['media_path'] ?? '').isNotEmpty && item['media_type'] == 'image')
          Padding(padding: const EdgeInsets.only(top: 10), child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.file(File(item['media_path']!), height: 190, width: double.infinity, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const Text('تعذر عرض الصورة المرفقة')))),
        if ((item['media_path'] ?? '').isNotEmpty && item['media_type'] == 'video')
          const ListTile(leading: Icon(Icons.video_library, color: neon), title: Text('فيديو مرفق من الجهاز')),
        if ((item['media_url'] ?? '').isNotEmpty)
          TextButton.icon(onPressed: () => _url(item['media_url']!), icon: const Icon(Icons.open_in_new), label: const Text('فتح رابط الوسائط')),
      ])))),
    const SizedBox(height: 12),
    _note('ملاحظة مهمة: الأخبار تُحفظ على هذا الجهاز فقط حالياً. حتى تظهر الأخبار لكل مستخدمي التطبيق نحتاج ربط خدمة نشر ومزامنة آمنة على الإنترنت.'),
    const Center(child: Text('© Alfredo — جميع الحقوق محفوظة', style: TextStyle(color: Colors.white38, fontSize: 11))),
  ]);

  Future<void> _ownerPublishNews() async {
    if (adminPin.isEmpty) {
      final pin = TextEditingController();
      final confirm = TextEditingController();
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        backgroundColor: panel, title: const Text('إنشاء رمز لوحة الفريدو'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('أنشئ رمزاً خاصاً للنشر على هذا الجهاز. لا تشاركه مع أحد.'),
          TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'رمز من 4 أرقام أو أكثر')),
          TextField(controller: confirm, obscureText: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'تأكيد الرمز')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ الرمز'))],
      ));
      if (ok != true) return;
      if (pin.text.length < 4 || pin.text != confirm.text) { _toast('الرمز غير متطابق أو أقصر من 4 أرقام'); return; }
      adminPin = pin.text;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('owner_news_pin', adminPin);
    } else {
      final pin = TextEditingController();
      final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        backgroundColor: panel, title: const Text('دخول لوحة الفريدو'),
        content: TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'رمز النشر')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('دخول'))],
      ));
      if (ok != true) return;
      if (pin.text != adminPin) { _toast('رمز النشر غير صحيح'); return; }
    }
    final titleController = TextEditingController();
    final bodyController = TextEditingController();
    final mediaUrlController = TextEditingController();
    selectedNewsMediaPath = null;
    selectedNewsMediaType = '';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
      builder: (ctx, dialogSetState) => AlertDialog(
      backgroundColor: panel, title: const Text('نشر خبر أو إعلان'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: titleController, decoration: const InputDecoration(labelText: 'عنوان الخبر')),
        TextField(controller: bodyController, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'تفاصيل الخبر')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () async {
            final x = await newsPicker.pickImage(source: ImageSource.gallery, imageQuality: 88);
            if (x != null) dialogSetState(() { selectedNewsMediaPath = x.path; selectedNewsMediaType = 'image'; });
          }, icon: const Icon(Icons.image), label: const Text('اختيار صورة'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: () async {
            final x = await newsPicker.pickVideo(source: ImageSource.gallery);
            if (x != null) dialogSetState(() { selectedNewsMediaPath = x.path; selectedNewsMediaType = 'video'; });
          }, icon: const Icon(Icons.video_library), label: const Text('اختيار فيديو'))),
        ]),
        if (selectedNewsMediaPath != null) Text('مرفق: ${selectedNewsMediaPath!.split('/').last}', maxLines: 1, overflow: TextOverflow.ellipsis),
        TextField(controller: mediaUrlController, keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'رابط صورة أو فيديو (اختياري)', hintText: 'https://...')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نشر'))],
    )));
    if (ok != true) return;
    if (titleController.text.trim().isEmpty || bodyController.text.trim().isEmpty) { _toast('اكتب العنوان والتفاصيل'); return; }
    final mediaUrl = mediaUrlController.text.trim();
    if (mediaUrl.isNotEmpty && (Uri.tryParse(mediaUrl)?.hasAbsolutePath != true || !mediaUrl.startsWith('http'))) {
      _toast('الرابط غير صالح'); return;
    }
    newsItems.add({'title': titleController.text.trim(), 'body': bodyController.text.trim(),
      'date': DateTime.now().toString().substring(0, 16),
      'media_path': selectedNewsMediaPath ?? '', 'media_type': selectedNewsMediaType, 'media_url': mediaUrl});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('owner_news_items', jsonEncode(newsItems));
    if (mounted) setState(() => _toast('تم نشر الخبر على هذا الجهاز'));
  }

  Future<void> _saveDraftPlan() async {
    if (draftPicksController.text.trim().isEmpty && draftBansController.text.trim().isEmpty) {
      _toast('اكتب اختيارات أو حظورات المسودة أولاً'); return;
    }
    final entry = <String, String>{
      'enemy': draftEnemyController.text.trim().isEmpty ? 'خصم غير محدد' : draftEnemyController.text.trim(),
      'bans': draftBansController.text.trim(), 'picks': draftPicksController.text.trim(),
      'notes': draftNotesController.text.trim(),
      'date': DateTime.now().toLocal().toString().substring(0, 16),
    };
    setState(() { savedDrafts.insert(0, entry); draftNotesController.clear(); });
    final p = await SharedPreferences.getInstance();
    await p.setString('saved_draft_plans', jsonEncode(savedDrafts));
    if (mounted) _toast('انحفظت خطة الـ Draft محلياً');
  }

  Widget _draftPlannerCard() => Card(color: panel, child: Padding(
    padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Icon(Icons.sports_esports, color: neon), const SizedBox(width: 8),
        const Expanded(child: Text('مخطط Draft — الحظر والاختيار', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)))]),
      const SizedBox(height: 6),
      const Text('جهّز الحظورات والاختيارات قبل المباراة وسجّل سبب كل قرار.', style: TextStyle(color: Colors.white60, fontSize: 11)),
      const SizedBox(height: 10),
      TextField(controller: draftEnemyController, decoration: const InputDecoration(labelText: 'الفريق أو الخصم')),
      TextField(controller: draftBansController, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'الأبطال المحظورون', hintText: 'مثلاً: هانزو، فاني')),
      TextField(controller: draftPicksController, minLines: 1, maxLines: 3, decoration: const InputDecoration(labelText: 'اختيارات فريقنا', hintText: 'EXP / Jungle / Mid / Gold / Roam')),
      TextField(controller: draftNotesController, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'سبب الاختيارات والخطة')),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveDraftPlan,
        icon: const Icon(Icons.save), label: const Text('حفظ خطة Draft'))),
      if (savedDrafts.isNotEmpty) ...[
        const Divider(height: 22), const Text('خطط Draft المحفوظة', style: TextStyle(fontWeight: FontWeight.bold)),
        ...savedDrafts.asMap().entries.take(8).map((entry) => ListTile(
          contentPadding: EdgeInsets.zero, title: Text(entry.value['enemy'] ?? 'خصم'),
          subtitle: Text('حظر: ${entry.value['bans'] ?? '—'}\\nاختيار: ${entry.value['picks'] ?? '—'}', maxLines: 3),
          trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
            setState(() => savedDrafts.removeAt(entry.key));
            final p = await SharedPreferences.getInstance(); await p.setString('saved_draft_plans', jsonEncode(savedDrafts));
          }),
        )),
      ],
    ]),
  ));

  Widget _analysisPage() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('محلل التشكيلات والخطط'),
    _draftPlannerCard(),
    _note('كوّن تشكيلة Mobile Legends حسب الأدوار، واكتب خطة الفريق ونقاط القوة والضعف. هذه أداة تنظيم وتحليل يدوي وليست قراءة تلقائية لصورة المباراة بعد.'),
    DropdownButtonFormField<String>(value: formation, decoration: const InputDecoration(labelText: 'التوزيع / الخطة'),
      items: const ['1-3-1','1-2-2','2-1-2','ضغط مبكر','لعب متأخر'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
      onChanged: (v) { if (v != null) setState(() => formation = v); }),
    const SizedBox(height: 12),
    _lineupField('EXP Lane', expController, 'اسم بطل EXP'),
    _lineupField('Jungle', jungleController, 'اسم بطل الغابة'),
    _lineupField('Mid Lane', midController, 'اسم بطل الوسط'),
    _lineupField('Gold Lane', goldController, 'اسم بطل الذهب'),
    _lineupField('Roam', roamController, 'اسم بطل التجوال'),
    const SizedBox(height: 10), _heading('بناءات الأبطال والتطوير'),
    TextField(controller: buildController, minLines: 2, maxLines: 4,
      decoration: const InputDecoration(labelText: 'Build / العناصر والشعار', hintText: 'اكتب ترتيب العناصر والشعار والتعويذة المناسبة...')),
    const SizedBox(height: 10),
    TextField(controller: counterController, minLines: 2, maxLines: 4,
      decoration: const InputDecoration(labelText: 'الكاونترات ونقاط الضعف', hintText: 'منو يواجه تشكيلتك؟ ومنو لازم تستهدف؟')),
    const SizedBox(height: 10),
    TextField(controller: tacticController, minLines: 3, maxLines: 6,
      decoration: const InputDecoration(labelText: 'الخطة والتكتيك', hintText: 'مثلاً: ضغط على التنين، حماية الماركس، توقيت الدخول...')),
    const SizedBox(height: 12),
    FilledButton.icon(onPressed: _saveLineup, icon: const Icon(Icons.save), label: const Text('حفظ التشكيلة')),
    const SizedBox(height: 18), _heading('تشكيلاتي المحفوظة'),
    if (savedLineups.isEmpty) _note('ما عندك تشكيلات محفوظة بعد.'),
    ...savedLineups.asMap().entries.map((entry) => Card(color: panel, child: ListTile(
      title: Text(entry.value['name'] ?? 'تشكيلة'),
      subtitle: Text('الخطة: ${entry.value['formation'] ?? ''} • ${entry.value['heroes'] ?? ''}\nBuild: ${entry.value['build'] ?? 'غير محدد'}', maxLines: 3),
      trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
        setState(() => savedLineups.removeAt(entry.key));
        final p = await SharedPreferences.getInstance(); await p.setString('saved_lineups', jsonEncode(savedLineups));
      }),
    ))),
    const SizedBox(height: 12),
    const Center(child: Text('© Alfredo — جميع الحقوق محفوظة', style: TextStyle(color: Colors.white38, fontSize: 11))),
  ]);

  Widget _lineupField(String role, TextEditingController controller, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: TextField(controller: controller, decoration: InputDecoration(labelText: role, hintText: hint, prefixIcon: const Icon(Icons.person_outline))),
  );

  Future<void> _saveLineup() async {
    final heroes = [expController.text, jungleController.text, midController.text, goldController.text, roamController.text];
    if (heroes.every((v) => v.trim().isEmpty)) { _toast('أدخل أسماء الأبطال أولاً'); return; }
    final name = 'تشكيلة ${savedLineups.length + 1}';
    savedLineups.add({'name': name, 'formation': formation, 'heroes': heroes.map((v) => v.trim().isEmpty ? '—' : v.trim()).join(' / '),
      'tactic': tacticController.text.trim(), 'build': buildController.text.trim(), 'counters': counterController.text.trim()});
    final p = await SharedPreferences.getInstance(); await p.setString('saved_lineups', jsonEncode(savedLineups));
    if (mounted) setState(() => _toast('تم حفظ التشكيلة'));
  }

  String _formatSession(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$minutes:$seconds' : '$minutes:$seconds';
  }

  void _startSession() {
    if (sessionWatch.isRunning) return;
    sessionWatch.reset();
    sessionWatch.start();
    sessionTicker?.cancel();
    objectiveTicker?.cancel();
    objectiveTicker?.cancel();
    sessionTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => sessionElapsed = _formatSession(sessionWatch.elapsed));
    });
    setState(() => sessionElapsed = '00:00');
  }

  Future<void> _finishSession() async {
    if (!sessionWatch.isRunning) return;
    sessionWatch.stop();
    sessionTicker?.cancel();
    final duration = _formatSession(sessionWatch.elapsed);
    final entry = <String, String>{
      'duration': duration,
      'date': DateTime.now().toLocal().toString().substring(0, 16),
    };
    sessionLogs.insert(0, entry);
    if (sessionLogs.length > 30) sessionLogs.removeRange(30, sessionLogs.length);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('game_session_logs', jsonEncode(sessionLogs));
    if (mounted) setState(() => sessionElapsed = duration);
    if (mounted) _toast('انحفظت جلسة اللعب: $duration');
  }

  Widget _sessionTimerCard() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFF21164A), Color(0xFF10263A)]),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF9B72FF).withValues(alpha: .35)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.timer_outlined, color: neon),
        const SizedBox(width: 8),
        const Expanded(child: Text('مؤقت جلسة اللعب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
        if (sessionWatch.isRunning) const Text('● مباشر', style: TextStyle(color: lime, fontSize: 11)),
      ]),
      const SizedBox(height: 10),
      Center(child: Text(sessionElapsed, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 2))),
      const SizedBox(height: 10),
      SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: sessionWatch.isRunning ? _finishSession : _startSession,
        icon: Icon(sessionWatch.isRunning ? Icons.stop_circle_outlined : Icons.play_arrow),
        label: Text(sessionWatch.isRunning ? 'إنهاء وحفظ الجلسة' : 'ابدأ جلسة اللعب'),
      )),
      if (sessionLogs.isNotEmpty) ...[
        const SizedBox(height: 10),
        const Text('آخر الجلسات المحفوظة', style: TextStyle(color: Colors.white70, fontSize: 12)),
        ...sessionLogs.take(3).map((entry) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(children: [
            const Icon(Icons.history, size: 15, color: neon),
            const SizedBox(width: 6),
            Expanded(child: Text(entry['date'] ?? '', style: const TextStyle(fontSize: 11, color: Colors.white60))),
            Text(entry['duration'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          ]),
        )),
      ],
    ]),
  );


  Widget _matchStatsPage() {
    final byHero = <String, List<Map<String, String>>>{};
    for (final match in matchLogs) {
      final hero = (match['hero'] ?? '').trim().isEmpty ? 'غير محدد' : match['hero']!.trim();
      byHero.putIfAbsent(hero, () => <Map<String, String>>[]).add(match);
    }
    final heroStats = byHero.entries.map((entry) {
      final wins = entry.value.where((m) => m['result'] == 'فوز').length;
      final avgKda = entry.value.fold<double>(0, (sum, m) => sum + (double.tryParse(m['kda'] ?? '') ?? 0)) / entry.value.length;
      return <String, dynamic>{'hero': entry.key, 'games': entry.value.length, 'wins': wins,
        'rate': (wins * 100 / entry.value.length).round(), 'kda': avgKda};
    }).toList()..sort((a, b) => (b['games'] as int).compareTo(a['games'] as int));
    final wins = matchLogs.where((m) => m['result'] == 'فوز').length;
    final losses = matchLogs.where((m) => m['result'] == 'خسارة').length;
    final averageKda = matchLogs.isEmpty ? 0.0 :
      matchLogs.fold<double>(0, (sum, m) => sum + (double.tryParse(m['kda'] ?? '') ?? 0)) / matchLogs.length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _heading('لوحة أداء اللاعب'),
      Row(children: [
        Expanded(child: _metric('إجمالي المباريات', matchLogs.length.toString())),
        const SizedBox(width: 7), Expanded(child: _metric('الانتصارات', wins.toString())),
        const SizedBox(width: 7), Expanded(child: _metric('الخسارات', losses.toString())),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _metric('نسبة الفوز', matchLogs.isEmpty ? '—' : '${(wins * 100 / matchLogs.length).round()}%')),
        const SizedBox(width: 7), Expanded(child: _metric('متوسط KDA', matchLogs.isEmpty ? '—' : averageKda.toStringAsFixed(2))),
      ]),
      const SizedBox(height: 18), _heading('أداء كل بطل'),
      if (heroStats.isEmpty) _note('سجّل نتائج مبارياتك حتى تظهر مقارنة الأبطال هنا.'),
      ...heroStats.map((s) => Card(color: panel, child: Padding(
        padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(s['hero'] as String, style: const TextStyle(fontWeight: FontWeight.bold))),
            Text('${s['games']} مباراة', style: const TextStyle(color: Colors.white60, fontSize: 11))]),
          const SizedBox(height: 7),
          Row(children: [
            Expanded(child: Text('فوز ${s['wins']} • نسبة ${s['rate']}%', style: const TextStyle(color: lime, fontSize: 11))),
            Text('متوسط KDA ${(s['kda'] as double).toStringAsFixed(2)}', style: const TextStyle(color: neon, fontSize: 11)),
          ]),
          const SizedBox(height: 7),
          ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(
            value: (s['rate'] as int) / 100, minHeight: 7, backgroundColor: Colors.white12, color: lime)),
        ]),
      ))),
      const SizedBox(height: 18), _heading('آخر النتائج'),
      if (matchLogs.isEmpty) _note('لا توجد مباريات مسجلة بعد.'),
      ...matchLogs.take(10).map((m) => Card(color: panel, child: ListTile(
        dense: true, title: Text('${m['hero']} • ${m['result']}'),
        subtitle: Text('${m['date']}  |  K/D/A: ${m['kills']}/${m['deaths']}/${m['assists']}'),
        trailing: Text('KDA ${m['kda']}', style: const TextStyle(color: neon, fontWeight: FontWeight.bold)),
      ))),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: _saveMatchLog, icon: const Icon(Icons.add), label: const Text('تسجيل مباراة جديدة'))),
      const SizedBox(height: 10),
      _note('التحليل يعتمد على النتائج التي تدخلها يدوياً، ولا يقرأ بيانات Mobile Legends تلقائياً. كل الإحصائيات محفوظة محلياً.'),
    ]);
  }


  Future<void> _addTournament() async {
    final name = tournamentController.text.trim();
    if (name.isEmpty) { _toast('اكتب اسم البطولة أو التحدي'); return; }
    setState(() => tournaments.insert(0, {'name': name, 'status': 'قيد التحضير', 'date': DateTime.now().toLocal().toString().substring(0, 10)}));
    tournamentController.clear();
    final p = await SharedPreferences.getInstance();
    await p.setString('tournament_records', jsonEncode(tournaments));
  }

  Future<void> _setTournamentStatus(int index, String status) async {
    setState(() => tournaments[index]['status'] = status);
    final p = await SharedPreferences.getInstance();
    await p.setString('tournament_records', jsonEncode(tournaments));
  }

  Widget _tournamentsPage() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('البطولات والتحديات الشخصية'),
    TextField(controller: tournamentController, decoration: const InputDecoration(labelText: 'اسم البطولة أو التحدي')),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: _addTournament, icon: const Icon(Icons.add), label: const Text('إنشاء')),
    const SizedBox(height: 12),
    _note('تُحفظ البطولات محلياً على هذا الجهاز. لا يوجد تسجيل لاعبين أو مزامنة أونلاين حالياً.'),
    ...tournaments.asMap().entries.map((entry) => Card(color: panel, child: ListTile(
      title: Text(entry.value['name'] ?? ''),
      subtitle: Text('${entry.value['date'] ?? ''} • ${entry.value['status'] ?? ''}'),
      trailing: PopupMenuButton<String>(
        onSelected: (value) => _setTournamentStatus(entry.key, value),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'قيد التحضير', child: Text('قيد التحضير')),
          PopupMenuItem(value: 'جارية', child: Text('جارية')),
          PopupMenuItem(value: 'مكتملة', child: Text('مكتملة')),
        ],
      ),
    ))),
  ]);

  Widget _counterPickPage() {
    const data = <String, List<String>>{
      'قاتل': ['فرانكو','كاجا','أطلس','مينوتور'],
      'ساحر': ['هارلي','لينغ','هيليوس','سيلفانا'],
      'رامي': ['كلود','بروونو','ميليسا','بياتريكس'],
      'مقاتل': ['ديـرث','تيريزلا','إكس بورغ','فوفو'],
      'دبابة': ['ديمون','فالير','كاجا','ديغّي'],
    };
    final counters = data[counterEnemy] ?? const <String>[];
    return ListView(padding: const EdgeInsets.all(16), children: [
      _heading('مساعد Counter Picks'),
      _note('اختَر نوع الخصم لعرض اقتراحات أولية. هذه قائمة إرشادية ثابتة وليست بيانات Meta مباشرة، وقد تختلف حسب التحديث والمهارة.'),
      DropdownButtonFormField<String>(value: counterEnemy, decoration: const InputDecoration(labelText: 'نوع بطل الخصم'),
        items: data.keys.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) => setState(() => counterEnemy = v ?? counterEnemy)),
      const SizedBox(height: 12), _heading('اقتراحات للمراجعة'),
      ...counters.map((hero) => Card(color: panel, child: ListTile(leading: const Icon(Icons.shield, color: neon), title: Text(hero), subtitle: const Text('اقتراح للمراجعة — تحقق من التشكيلة والـ patch الحالي')))),
    ]);
  }

  Widget _objectivesPage() => ListView(padding: const EdgeInsets.all(16), children: [_competitiveToolsCard()]);

  Widget _settingsPage() => ListView(padding: const EdgeInsets.all(16), children: [
    _heading('تخصيص المظهر'),
    _note('اختر لون الواجهة؛ يتغير لون عناصر Material الرئيسية ويحفظ اختيارك على الجهاز.'),
    ...['نيون أزرق','بنفسجي','أخضر','أحمر'].map((theme) => _choice(theme, 'حفظ اختيار المظهر', selectedTheme == theme, () async {
      setState(() => selectedTheme = theme);
      final p = await SharedPreferences.getInstance(); await p.setString('selected_theme', theme);
    })),
    _heading('سجل اختبارات الشبكة'),
    ...networkHistory.take(10).map((e) => Card(color: panel, child: ListTile(title: Text('${e['avg']} • تذبذب ${e['spread']}'), subtitle: Text(e['date'] ?? '')))),
  ]);

  Widget _featuresPage() {
    const implemented = <String>{
      'فحص التطبيقات المثبتة','تشغيل اللعبة من داخل التطبيق','عرض أيقونة اللعبة واسم الحزمة','ملاحظات خاصة بكل لعبة','آخر الألعاب التي تم تشغيلها',
      'ترتيب التطبيقات أبجدياً','اختبار استجابة HTTP','حساب متوسط الاستجابة','حساب تذبذب الاستجابة',
      'إظهار فشل اختبار الاتصال','ملف هدف 60 FPS','ملف هدف 90 FPS','ملف هدف 120 FPS',
      'ملفات منظور متوازن وعريض ولوحي','تسجيل تسلسل المهارات يدوياً','تسمية الكومبو باسم البطل',
      'حفظ الكومبوهات محلياً','تعديل اسم الكومبو','حذف الكومبو','تدريب بخطوات متتابعة',
      'فاصل زمني قابل للتعديل','عد تنازلي قبل التدريب','إيقاف التدريب','روابط مزودي VPN الرسمية',
      'واجهة عربية','مظهر داكن','استيراد وتصدير JSON','بحث داخل مكتبة الألعاب','قائمة الألعاب المفضلة','فلترة الألعاب بالمفضلة',
      'تسجيل نتائج المباريات يدوياً','حساب KDA من النتائج المحفوظة','مقارنة أداء كل بطل ونسبة فوزه ومتوسط KDA','مخطط Draft للحظر والاختيار','حفظ خطط Draft ومراجعتها','عداد جولات إتقان الكومبو','سجل محلي للبطولات والتحديات',
      'اقتراحات Counter Picks إرشادية','مؤقتات Turtle وLord وBuff','سجل اختبارات الشبكة',
      'تخصيص لون الواجهة وحفظ الاختيار',
    };
    final groups = <String, List<String>>{
      'الألعاب والتطبيقات': [
        'فحص التطبيقات المثبتة','تشغيل اللعبة من داخل التطبيق','عرض أيقونة اللعبة واسم الحزمة',
        'ترتيب التطبيقات أبجدياً','بحث داخل مكتبة الألعاب','قائمة الألعاب المفضلة','فلترة الألعاب بالمفضلة','ملاحظات خاصة بكل لعبة','آخر الألعاب التي تم تشغيلها',
        'إخفاء التطبيقات من القائمة','تصنيف الألعاب حسب النوع','ملف مستقل لكل لعبة',
        'ملاحظات خاصة بكل لعبة','آخر الألعاب التي تم تشغيلها','اختصارات تشغيل سريعة',
      ],
      'الشبكة والاتصال': [
        'اختبار استجابة HTTP','حساب متوسط الاستجابة','حساب تذبذب الاستجابة',
        'إظهار فشل اختبار الاتصال','اختبار عدة نقاط اتصال','سجل اختبارات الاتصال',
        'مقارنة Wi-Fi وبيانات الهاتف','تنبيه ارتفاع التأخير','اختبار فقد الاتصال',
        'اختبار ثبات الاتصال لفترة طويلة','دليل تحسين الراوتر','نصائح اختيار DNS','سجل اختبارات HTTP',
      ],
      'الأداء والتخصيص': [
        'ملف هدف 60 FPS','ملف هدف 90 FPS','ملف هدف 120 FPS',
        'ملفات منظور متوازن وعريض ولوحي','معلومات الجهاز وإصدار أندرويد',
        'مراقبة FPS عبر واجهة نظام مدعومة','قراءة حرارة البطارية عند دعم الجهاز',
        'فحص مساحة التخزين','تنبيه انخفاض المساحة','تذكير إغلاق التطبيقات غير الضرورية',
        'ملفات رسومات لكل لعبة','مقارنة إعدادات الأداء','مؤقت جلسة اللعب',
      ],
      'مسجل الكومبوهات والتدريب': [
        'تسجيل تسلسل المهارات يدوياً','تسمية الكومبو باسم البطل',
        'حفظ الكومبوهات محلياً','تعديل اسم الكومبو','حذف الكومبو',
        'تدريب بخطوات متتابعة','فاصل زمني قابل للتعديل','عد تنازلي قبل التدريب',
        'إيقاف التدريب','مكتبة كومبوهات لكل بطل','نسخ الكومبو ومشاركته',
        'استيراد وتصدير JSON','ملاحظات توقيت لكل حركة','مستوى إتقان لكل كومبو',
        'قوالب أبطال جاهزة','تذكير جلسة تدريب يومية',
      ],
      'أدوات مساعدة': [
        'روابط مزودي VPN الرسمية','مقارنة الاتصال مع VPN وبدونه',
        'دليل حماية الحساب','تذكير الاستراحة وشرب الماء','مؤقت تركيز اللعب',
        'قائمة أهداف يومية','سجل جلسات اللعب','إحصائيات أسبوعية',
        'مركز أخبار تحديثات الألعاب','قاموس مصطلحات الألعاب',
      ],
      'الإحصائيات والبطولات والأدوات الجديدة': [
        'تسجيل نتائج المباريات يدوياً','حساب KDA من النتائج المحفوظة','مقارنة أداء كل بطل ونسبة فوزه ومتوسط KDA',
        'مخطط Draft للحظر والاختيار','حفظ خطط Draft ومراجعتها','عداد جولات إتقان الكومبو','سجل محلي للبطولات والتحديات','تغيير حالة البطولة (تحضير/جارية/مكتملة)',
        'اقتراحات Counter Picks إرشادية','مؤقتات Turtle وLord وBuff',
        'سجل اختبارات الشبكة','تخصيص لون الواجهة وحفظ الاختيار',
      ],
      'ميزات متقدمة مخطط لها': [
        'تسجيل اللمسات عبر خدمة إمكانية الوصول بموافقة صريحة',
        'إعادة تشغيل اللمسات إذا سمحت اللعبة وشروطها',
        'نافذة عائمة للأدوات على الأجهزة المدعومة',
        'مزامنة اختيارية بين أجهزتك','نسخ احتياطي مشفر',
        'تحليل لقطة التشكيلة بالذكاء الاصطناعي','اقتراح خطط وتبديلات',
        'مقارنة بناءات الأبطال','مساعد إعدادات الحساسية',
        'دعم يد التحكم','تخصيص اختصارات خارج اللعبة',
        'إشعارات تحديثات الألعاب','تصدير تقرير أداء PDF',
      ],
    };
    final total = groups.values.fold<int>(0, (n, items) => n + items.length);
    final done = groups.values.expand((e) => e).where(implemented.contains).length;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sessionTimerCard(),
      _competitiveToolsCard(),
      Text(total.toString() + ' ميزة مخططة', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 5),
      Text(done.toString() + ' متوفرة حالياً • ' + (total - done).toString() + ' ضمن مراحل التطوير', style: const TextStyle(color: Colors.white60)),
      const SizedBox(height: 12),
      Row(children: [
        const Icon(Icons.check_circle, color: lime, size: 16), const SizedBox(width: 5),
        const Text('منفذة', style: TextStyle(fontSize: 11, color: Colors.white70)),
        const SizedBox(width: 16), const Icon(Icons.upcoming, color: Colors.orangeAccent, size: 16),
        const SizedBox(width: 5), const Text('مخططة وليست مفعّلة بعد', style: TextStyle(fontSize: 11, color: Colors.white70)),
      ]),
      const SizedBox(height: 10),
      ...groups.entries.map((group) => Card(
        color: panel,
        child: ExpansionTile(
          title: Text(group.key, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(group.value.where(implemented.contains).length.toString() + ' من ' + group.value.length.toString() + ' متوفرة'),
          children: group.value.map((feature) {
            final ready = implemented.contains(feature);
            return ListTile(
              dense: true,
              leading: Icon(ready ? Icons.check_circle : Icons.upcoming,
                color: ready ? lime : Colors.orangeAccent, size: 19),
              title: Text(feature, style: const TextStyle(fontSize: 12)),
              trailing: Text(ready ? 'جاهزة' : 'لاحقاً',
                style: TextStyle(fontSize: 10, color: ready ? lime : Colors.orangeAccent)),
            );
          }).toList(),
        ),
      )),
      const SizedBox(height: 8),
      _heading('النسخ الاحتياطي ونقل بياناتك'),
      _note('انسخ نسخة من الكومبوهات والجلسات والتشكيلات والأخبار والمفضلة وملاحظات الألعاب، ثم الصقها في مكان آمن. الاستعادة تستبدل البيانات المحلية بهذه النسخة.'),
      Row(children: [
        Expanded(child: OutlinedButton.icon(onPressed: _exportFullBackup,
          icon: const Icon(Icons.backup_outlined), label: const Text('نسخ احتياطي'))),
        const SizedBox(width: 8),
        Expanded(child: FilledButton.icon(onPressed: _importFullBackup,
          icon: const Icon(Icons.restore), label: const Text('استعادة'))),
      ]),
      const SizedBox(height: 12),
      _note('مهم: البنود المخططة ليست وظائف مفعّلة. أتمتة اللمس وFPS العائم وتحليل الصور تحتاج صلاحيات وتطويراً واختبارات منفصلة، وقد تمنعها شروط بعض الألعاب. لا نغيّر ملفات اللعبة ولا نطلب بيانات حسابك.'),
    ]);
  }

  Future<void> _exportFullBackup() async {
    final backup = <String, dynamic>{
      'format': 'gaming_hub_x_backup',
      'version': 1,
      'created_at': DateTime.now().toIso8601String(),
      'combos': combos,
      'sessions': sessionLogs,
      'lineups': savedLineups,
      'draft_plans': savedDrafts,
      'news': newsItems,
      'favorites': favoritePackages.toList(),
      'game_notes': gameNotes,
      'match_logs': matchLogs,
      'completed_daily_goals': completedGoals.toList(),
      'fps': fps,
      'tablet': tablet,
      'tournaments': tournaments,
      'network_history': networkHistory,
      'selected_theme': selectedTheme,
    };
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(backup)));
    if (mounted) _toast('تم نسخ النسخة الاحتياطية. احتفظ بالنص بمكان آمن.');
  }

  Future<void> _importFullBackup() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      backgroundColor: panel,
      title: const Text('استعادة نسخة احتياطية'),
      content: TextField(controller: controller, minLines: 5, maxLines: 10,
        decoration: const InputDecoration(hintText: 'الصق نص النسخة الاحتياطية JSON هنا')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('استعادة')),
      ],
    ));
    if (ok != true) return;
    try {
      final data = jsonDecode(controller.text) as Map<String, dynamic>;
      if (data['format'] != 'gaming_hub_x_backup' || data['version'] != 1) {
        throw const FormatException('Unsupported backup');
      }
      final restoredCombos = (data['combos'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final restoredSessions = (data['sessions'] as List? ?? const [])
          .map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredLineups = (data['lineups'] as List? ?? const [])
          .map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredDrafts = (data['draft_plans'] as List? ?? const []).map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredNews = (data['news'] as List? ?? const [])
          .map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredFavorites = (data['favorites'] as List? ?? const []).cast<String>();
      final restoredNotes = Map<String, String>.from(data['game_notes'] as Map? ?? const {});
      final restoredMatches = (data['match_logs'] as List? ?? const []).map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredGoals = (data['completed_daily_goals'] as List? ?? const []).cast<String>();
      final restoredTournaments = (data['tournaments'] as List? ?? const []).map((e) => Map<String, String>.from(e as Map)).toList();
      final restoredNetwork = (data['network_history'] as List? ?? const []).map((e) => Map<String, String>.from(e as Map)).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('saved_combos', jsonEncode(restoredCombos));
      await prefs.setString('game_session_logs', jsonEncode(restoredSessions));
      await prefs.setString('saved_lineups', jsonEncode(restoredLineups));
      await prefs.setString('saved_draft_plans', jsonEncode(restoredDrafts));
      await prefs.setString('owner_news_items', jsonEncode(restoredNews));
      await prefs.setStringList('favorite_packages', restoredFavorites);
      await prefs.setString('game_notes', jsonEncode(restoredNotes));
      await prefs.setString('match_logs', jsonEncode(restoredMatches));
      await prefs.setStringList('completed_daily_goals', restoredGoals);
      await prefs.setString('tournament_records', jsonEncode(restoredTournaments));
      await prefs.setString('network_history', jsonEncode(restoredNetwork));
      if (data['selected_theme'] is String) await prefs.setString('selected_theme', data['selected_theme'] as String);
      if (data['fps'] is int) await prefs.setInt('fps', data['fps'] as int);
      if (data['tablet'] is String) await prefs.setString('tablet', data['tablet'] as String);
      if (!mounted) return;
      setState(() {
        combos..clear()..addAll(restoredCombos);
        sessionLogs..clear()..addAll(restoredSessions);
        savedLineups..clear()..addAll(restoredLineups);
        savedDrafts..clear()..addAll(restoredDrafts);
        newsItems..clear()..addAll(restoredNews);
        favoritePackages..clear()..addAll(restoredFavorites);
        gameNotes..clear()..addAll(restoredNotes);
        matchLogs..clear()..addAll(restoredMatches);
        completedGoals..clear()..addAll(restoredGoals);
        tournaments..clear()..addAll(restoredTournaments);
        networkHistory..clear()..addAll(restoredNetwork);
        selectedTheme = data['selected_theme'] is String ? data['selected_theme'] as String : selectedTheme;
        fps = data['fps'] is int ? data['fps'] as int : fps;
        tablet = data['tablet'] is String ? data['tablet'] as String : tablet;
      });
      _toast('تمت استعادة بياناتك. رمز لوحة النشر يبقى محفوظاً على هذا الجهاز.');
    } catch (_) {
      if (mounted) _toast('النسخة غير صالحة أو إصدارها غير مدعوم');
    }
  }

  Future<void> _saveMatchLog() async {
    final hero = TextEditingController();
    final kills = TextEditingController(text: '0');
    final deaths = TextEditingController(text: '0');
    final assists = TextEditingController(text: '0');
    String result = 'فوز';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      backgroundColor: panel, title: const Text('تسجيل مباراة'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: hero, decoration: const InputDecoration(labelText: 'البطل')),
        Row(children: [
          Expanded(child: TextField(controller: kills, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kills'))),
          const SizedBox(width: 8), Expanded(child: TextField(controller: deaths, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Deaths'))),
          const SizedBox(width: 8), Expanded(child: TextField(controller: assists, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Assists'))),
        ]),
        const SizedBox(height: 10),
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'فوز', label: Text('فوز')), ButtonSegment(value: 'خسارة', label: Text('خسارة'))], selected: {result}, onSelectionChanged: (v) => setDialog(() => result = v.first)),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ'))],
    )));
    if (ok != true) return;
    int number(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
    final k = number(kills), d = number(deaths), a = number(assists);
    matchLogs.insert(0, {'hero': hero.text.trim().isEmpty ? 'غير محدد' : hero.text.trim(), 'kills': k.toString(), 'deaths': d.toString(), 'assists': a.toString(), 'result': result, 'date': DateTime.now().toLocal().toString().substring(0, 16), 'kda': d == 0 ? (k + a).toStringAsFixed(1) : ((k + a) / d).toStringAsFixed(2)});
    if (matchLogs.length > 100) matchLogs.removeLast();
    final p = await SharedPreferences.getInstance(); await p.setString('match_logs', jsonEncode(matchLogs));
    if (mounted) setState(() {});
  }

  Future<void> _toggleDailyGoal(String goal, bool done) async {
    if (done) { completedGoals.add(goal); } else { completedGoals.remove(goal); }
    final p = await SharedPreferences.getInstance(); await p.setStringList('completed_daily_goals', completedGoals.toList());
    if (mounted) setState(() {});
  }

  void _startObjectiveTimer() {
    if (objectiveRunning) return;
    if (objectiveSeconds <= 0) objectiveSeconds = objectiveName == 'Lord' ? 180 : objectiveName == 'Turtle' ? 120 : 90;
    setState(() => objectiveRunning = true);
    objectiveTicker?.cancel();
    objectiveTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      if (objectiveSeconds <= 1) { timer.cancel(); setState(() { objectiveSeconds = 0; objectiveRunning = false; }); _toast('انتهى مؤقت ' + objectiveName); }
      else { setState(() => objectiveSeconds--); }
    });
  }

  void _resetObjectiveTimer() {
    objectiveTicker?.cancel();
    setState(() { objectiveRunning = false; objectiveSeconds = objectiveName == 'Lord' ? 180 : objectiveName == 'Turtle' ? 120 : 90; });
  }

  Widget _competitiveToolsCard() {
    final wins = matchLogs.where((m) => m['result'] == 'فوز').length;
    final losses = matchLogs.where((m) => m['result'] == 'خسارة').length;
    final winRate = matchLogs.isEmpty ? 0 : (wins * 100 / matchLogs.length).round();
    final clock = (objectiveSeconds ~/ 60).toString().padLeft(2, '0') + ':' + (objectiveSeconds % 60).toString().padLeft(2, '0');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('مركز الاحتراف والإحصائيات'),
      Row(children: [Expanded(child: _metric('المباريات', matchLogs.length.toString())), const SizedBox(width: 7), Expanded(child: _metric('الفوز', wins.toString())), const SizedBox(width: 7), Expanded(child: _metric('نسبة الفوز', winRate.toString() + '%'))]),
      const SizedBox(height: 8), SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _saveMatchLog, icon: const Icon(Icons.add_chart), label: const Text('تسجيل نتيجة مباراة'))),
      if (matchLogs.isNotEmpty) ...[const SizedBox(height: 6), Text('آخر المباريات • ' + losses.toString() + ' خسارة', style: const TextStyle(color: Colors.white60, fontSize: 11)), ...matchLogs.take(4).map((m) => Card(color: panel, child: ListTile(dense: true, title: Text((m['hero'] ?? '') + ' • ' + (m['result'] ?? '')), subtitle: Text((m['date'] ?? '') + ' | K/D/A: ' + (m['kills'] ?? '0') + '/' + (m['deaths'] ?? '0') + '/' + (m['assists'] ?? '0')), trailing: Text('KDA ' + (m['kda'] ?? '0'), style: const TextStyle(color: neon, fontWeight: FontWeight.bold)))))],
      const SizedBox(height: 14), _heading('أهداف التدريب اليومية'),
      ...dailyGoals.map((goal) => CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, value: completedGoals.contains(goal), title: Text(goal, style: const TextStyle(fontSize: 12)), activeColor: lime, onChanged: (v) => _toggleDailyGoal(goal, v ?? false))),
      const SizedBox(height: 8), _heading('مؤقت أهداف المباراة'),
      Card(color: panel, child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
        DropdownButtonFormField<String>(value: objectiveName, decoration: const InputDecoration(labelText: 'الهدف'), items: const [DropdownMenuItem(value: 'Lord', child: Text('Lord • 3 دقائق')), DropdownMenuItem(value: 'Turtle', child: Text('Turtle • دقيقتان')), DropdownMenuItem(value: 'Buff', child: Text('Buff • 90 ثانية'))], onChanged: objectiveRunning ? null : (v) { if (v == null) return; setState(() { objectiveName = v; objectiveSeconds = v == 'Lord' ? 180 : v == 'Turtle' ? 120 : 90; }); }),
        const SizedBox(height: 8), Text(clock, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 2)),
        Row(children: [Expanded(child: FilledButton.icon(onPressed: objectiveRunning ? () { objectiveTicker?.cancel(); setState(() => objectiveRunning = false); } : _startObjectiveTimer, icon: Icon(objectiveRunning ? Icons.pause : Icons.play_arrow), label: Text(objectiveRunning ? 'إيقاف مؤقت' : 'ابدأ'))), const SizedBox(width: 8), OutlinedButton.icon(onPressed: _resetObjectiveTimer, icon: const Icon(Icons.refresh), label: const Text('إعادة'))]),
      ]))),
      _note('مؤقتات Lord وTurtle وBuff أدوات تذكير قابلة للتعديل حسب المباراة، وليست قراءة مباشرة من داخل اللعبة.'),
    ]);
  }
  Future<void> _exportCombos() async {
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(combos)));
    if (mounted) _toast('تم نسخ نسخة JSON من الكومبوهات');
  }

  Future<void> _importCombos() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      backgroundColor: panel,
      title: const Text('استيراد كومبوهات JSON'),
      content: TextField(controller: controller, minLines: 4, maxLines: 9,
        decoration: const InputDecoration(hintText: 'الصق ملف JSON هنا')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('استيراد')),
      ],
    ));
    if (ok != true) return;
    try {
      final decoded = jsonDecode(controller.text) as List;
      final incoming = decoded.map((e) => Map<String, dynamic>.from(e as Map)).where((e) =>
        e['name'] is String && e['hero'] is String && e['steps'] is List).toList();
      setState(() => combos.addAll(incoming));
      await _saveCombos();
      if (mounted) _toast('تم استيراد ' + incoming.length.toString() + ' كومبو');
    } catch (_) {
      if (mounted) _toast('ملف JSON غير صالح أو تنسيقه غير مدعوم');
    }
  }

  @override
  void dispose() {
    sessionTicker?.cancel();
    expController.dispose(); jungleController.dispose(); midController.dispose();
    goldController.dispose(); roamController.dispose(); tacticController.dispose();
    buildController.dispose(); counterController.dispose();
    objectiveTicker?.cancel();
    tournamentController.dispose();
    super.dispose();
  }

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
