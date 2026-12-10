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

  @override
  void initState() { super.initState(); _loadPrefs(); _loadApps(); }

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
  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future<void> _url(String s) async {
    if (!await launchUrl(Uri.parse(s), mode: LaunchMode.externalApplication) && mounted) _toast('تعذر فتح الرابط');
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_home(), _games(), _performance(), _vpn()];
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
        _tile('مركز VPN', 'مزودون مجانيون', Icons.shield, () => setState(() => tab = 3)),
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
