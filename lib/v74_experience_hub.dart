import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cinema_hub.dart';
import 'enhanced_public_chat.dart';
import 'region_chat_hub.dart';
import 'v74_shared_space.dart';
import 'livekit_calls.dart';
import 'game_center.dart';
import 'watch_party.dart';
import 'premium_media_hub.dart';
import 'future_studio.dart';
import 'community_plus.dart';
import 'community_events.dart';
import 'v6_community_suite.dart';
import 'v60_app_health_center.dart';
import 'open_media_tools.dart';

const _v74Navy = Color(0xFF101426);
const _v74Panel = Color(0xFF1A2038);
const _v74Purple = Color(0xFF8B78FF);
const _v74Cyan = Color(0xFF35C8D5);
const _v74Gold = Color(0xFFE2B968);

class _V74Tool {
  final String title;
  final String subtitle;
  final String category;
  final IconData icon;
  final Color color;
  final Widget Function() page;
  const _V74Tool(this.title, this.subtitle, this.category, this.icon,
      this.color, this.page);
}

/// Unified experience launcher, local personalization and quick actions.
/// It reuses existing feature pages instead of replacing or duplicating them.
class V74ExperienceHubPage extends StatefulWidget {
  const V74ExperienceHubPage({super.key, this.directMessagesBuilder});
  final WidgetBuilder? directMessagesBuilder;

  @override
  State<V74ExperienceHubPage> createState() => _V74ExperienceHubPageState();
}

class _V74ExperienceHubPageState extends State<V74ExperienceHubPage> {
  final _search = TextEditingController();
  String _category = 'الكل';
  String _accent = 'purple';
  bool _compact = false;
  bool _reduceMotion = false;
  bool _dataSaver = false;
  bool _doNotDisturb = false;
  bool _floatingQuickPanel = true;
  Set<String> _favorites = <String>{};
  List<String> _recent = <String>[];
  bool _loading = true;

  static const _categories = <String>['الكل', 'التواصل', 'المشاهدة', 'الألعاب', 'الإبداع', 'المجتمع', 'المشاركة', 'الإدارة'];

  late final List<_V74Tool> _tools = <_V74Tool>[
    _V74Tool('الدردشة العامة', 'المحادثة والوسائط والردود والتفاعلات', 'التواصل',
        Icons.forum_rounded, _v74Purple, () => const EnhancedPublicChatPage()),
    _V74Tool('الرسائل الخاصة', 'محادثاتك الفردية مع الأعضاء', 'التواصل',
        Icons.mark_email_unread_rounded, _v74Cyan, () => widget.directMessagesBuilder?.call(context) ?? const RegionChatHubPage()),
    _V74Tool('السينما والمكتبة', 'أفلام ومسلسلات وأنمي ومفضلاتك', 'المشاهدة',
        Icons.movie_filter_rounded, const Color(0xFFB77BDB), () => const CinemaHubPage()),
    _V74Tool('المكالمات الصوتية والمرئية', 'اتصال مباشر عبر LiveKit مع إعدادات الاتصال الحالية', 'التواصل', Icons.video_call_rounded, _v74Cyan, () => const LiveKitCallsPage()),
    _V74Tool('غرف المشاهدة', 'مشاهدة متزامنة ودردشة جماعية', 'المشاهدة',
        Icons.live_tv_rounded, const Color(0xFFDB9D57), () => const WatchPartyLobbyPage()),
    _V74Tool('مكتبة الموسيقى', 'المشغل والصوت وقوائم الوسائط', 'المشاهدة',
        Icons.graphic_eq_rounded, _v74Cyan, () => const PremiumMediaHubPage()),
    _V74Tool('مركز الألعاب', 'الألعاب الفردية والثنائية والجماعية', 'الألعاب',
        Icons.sports_esports_rounded, const Color(0xFF55B88C), () => const GameCenterPage()),
    _V74Tool('استوديو الإبداع', 'أدوات صناعة المحتوى والتصميم', 'الإبداع',
        Icons.auto_awesome_rounded, _v74Purple, () => const FutureStudioPage()),
    _V74Tool('مجتمع الاهتمامات', 'المجموعات والنقاشات والاهتمامات', 'المجتمع',
        Icons.hub_rounded, _v74Cyan, () => const CommunityPlusPage()),
    _V74Tool('الفعاليات', 'الأنشطة والمواعيد والمسابقات', 'المجتمع',
        Icons.event_available_rounded, _v74Gold, () => const CommunityEventsPage()),
    _V74Tool('المجتمع الشامل', 'مساحات المجتمع وأدوات الأعضاء', 'المجتمع',
        Icons.diversity_3_rounded, const Color(0xFFB77BDB), () => const V6CommunitySuitePage()),
    _V74Tool('المساحة المشتركة', 'ملاحظات سحابية ورسائل مؤجلة للمستقبل', 'المشاركة', Icons.diversity_2_rounded, _v74Gold, () => const V74SharedSpacePage()),
    _V74Tool('صحة التطبيق', 'فحص الاتصال وذاكرة الصور والخدمات', 'الإدارة',
        Icons.health_and_safety_rounded, const Color(0xFF55B88C), () => const V60AppHealthPage()),
    _V74Tool('مختبر المكتبة المفتوحة', 'استيراد قوائم M3U ونسخ احتياطي وفحص المصادر والجودات والترجمات', 'المشاهدة', Icons.video_library_rounded, _v74Gold, () => const OpenMediaToolsPage()),
  ];

  Color get _accentColor => switch (_accent) {
    'cyan' => _v74Cyan,
    'gold' => _v74Gold,
    'blue' => const Color(0xFF5796F5),
    _ => _v74Purple,
  };

  List<_V74Tool> get _visibleTools {
    final q = _search.text.trim().toLowerCase();
    return _tools.where((tool) {
      final categoryMatch = _category == 'الكل' || tool.category == _category;
      final queryMatch = q.isEmpty ||
          tool.title.toLowerCase().contains(q) ||
          tool.subtitle.toLowerCase().contains(q) ||
          tool.category.toLowerCase().contains(q);
      return categoryMatch && queryMatch;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _loadPreferences();
    _search.addListener(_refresh);
  }

  void _refresh() { if (mounted) setState(() {}); }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _accent = prefs.getString('v74_accent') ?? 'purple';
      _compact = prefs.getBool('v74_compact') ?? false;
      _reduceMotion = prefs.getBool('v74_reduce_motion') ?? false;
      _dataSaver = prefs.getBool('v74_data_saver') ?? false;
      _doNotDisturb = prefs.getBool('v74_dnd') ?? false;
      _floatingQuickPanel = prefs.getBool('v74_quick_panel') ?? true;
      _favorites = (prefs.getStringList('v74_favorites') ?? <String>[]).toSet();
      _recent = prefs.getStringList('v74_recent') ?? <String>[];
      _loading = false;
    });
  }

  Future<void> _save(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) await prefs.setBool(key, value);
    if (value is String) await prefs.setString(key, value);
    if (value is List<String>) await prefs.setStringList(key, value);
  }

  Future<void> _open(_V74Tool tool) async {
    final recent = <String>[tool.title, ..._recent.where((v) => v != tool.title)].take(8).toList();
    setState(() => _recent = recent);
    await _save('v74_recent', recent);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => tool.page()));
    if (mounted) setState(() {});
  }

  Future<void> _toggleFavorite(_V74Tool tool) async {
    final next = Set<String>.from(_favorites);
    if (!next.add(tool.title)) next.remove(tool.title);
    setState(() => _favorites = next);
    await _save('v74_favorites', next.toList());
  }

  Future<void> _showQuickPanel() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: .58,
          minChildSize: .35,
          maxChildSize: .88,
          builder: (context, controller) => Container(
            decoration: const BoxDecoration(
              color: _v74Panel,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.all(18),
              children: [
                Center(child: Container(width: 42, height: 4,
                    decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(8)))),
                const SizedBox(height: 18),
                const Text('مركز الأوامر السريع', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Wrap(spacing: 9, runSpacing: 9, children: _tools.take(8).map((tool) =>
                  ActionChip(
                    avatar: Icon(tool.icon, color: tool.color, size: 18),
                    label: Text(tool.title),
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _open(tool);
                    },
                  )).toList()),
                const SizedBox(height: 14),
                const Text('آخر ما فتحته', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
                ..._recent.map((name) {
                  final matches = _tools.where((t) => t.title == name);
                  final tool = matches.isEmpty ? null : matches.first;
                  if (tool == null) return const SizedBox.shrink();
                  return ListTile(
                    leading: Icon(tool.icon, color: tool.color),
                    title: Text(tool.title, style: const TextStyle(color: Colors.white)),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white54, size: 15),
                    onTap: () { Navigator.pop(sheetContext); _open(tool); },
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showPersonalization() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _v74Panel,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            children: [
              const Text('تخصيص التجربة', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              const Text('لون الواجهة'),
              const SizedBox(height: 8),
              Wrap(spacing: 12, children: [
                for (final entry in <String, Color>{'purple': _v74Purple, 'cyan': _v74Cyan, 'blue': const Color(0xFF5796F5), 'gold': _v74Gold}.entries)
                  GestureDetector(
                    onTap: () async {
                      setState(() => _accent = entry.key);
                      setSheetState(() {});
                      await _save('v74_accent', entry.key);
                    },
                    child: CircleAvatar(
                      radius: 19,
                      backgroundColor: entry.value,
                      child: _accent == entry.key ? const Icon(Icons.check, color: Colors.white) : null,
                    ),
                  ),
              ]),
              SwitchListTile(
                value: _compact, title: const Text('بطاقات مضغوطة'),
                subtitle: const Text('تقليل ارتفاع البطاقات لتظهر عناصر أكثر'),
                onChanged: (v) async { setState(() => _compact = v); setSheetState(() {}); await _save('v74_compact', v); },
              ),
              SwitchListTile(
                value: _reduceMotion, title: const Text('تقليل الحركة'),
                subtitle: const Text('إيقاف الحركات الزائدة لتجربة أخف'),
                onChanged: (v) async { setState(() => _reduceMotion = v); setSheetState(() {}); await _save('v74_reduce_motion', v); },
              ),
              SwitchListTile(
                value: _dataSaver, title: const Text('توفير البيانات'),
                subtitle: const Text('يحفظ اختيارك محلياً؛ تطبيقه على كل مشغلات الوسائط يحتاج ربطاً إضافياً'),
                onChanged: (v) async { setState(() => _dataSaver = v); setSheetState(() {}); await _save('v74_data_saver', v); },
              ),
              SwitchListTile(
                value: _doNotDisturb, title: const Text('وضع عدم الإزعاج'),
                subtitle: const Text('يحفظ تفضيلك محلياً؛ لا يعطّل إشعارات النظام تلقائياً'),
                onChanged: (v) async { setState(() => _doNotDisturb = v); setSheetState(() {}); await _save('v74_dnd', v); },
              ),
              SwitchListTile(
                value: _floatingQuickPanel, title: const Text('زر الأوامر العائم'),
                onChanged: (v) async { setState(() => _floatingQuickPanel = v); setSheetState(() {}); await _save('v74_quick_panel', v); },
              ),
            ],
          )),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _search.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tools = _visibleTools;
    final favorites = _tools.where((t) => _favorites.contains(t.title)).toList();
    final recentTools = _recent.map((name) {
      final matches = _tools.where((t) => t.title == name);
      return matches.isEmpty ? null : matches.first;
    }).whereType<_V74Tool>().toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Theme(
        data: Theme.of(context).copyWith(
          scaffoldBackgroundColor: _v74Navy,
          colorScheme: Theme.of(context).colorScheme.copyWith(primary: _accentColor, secondary: _v74Cyan),
        ),
        child: Scaffold(
          appBar: AppBar(
            title: const Text('مركز التجربة V74', style: TextStyle(fontWeight: FontWeight.bold)),
            backgroundColor: _v74Navy,
            actions: [
              IconButton(tooltip: 'تخصيص التجربة', onPressed: _showPersonalization, icon: const Icon(Icons.tune_rounded)),
              IconButton(tooltip: 'مركز الأوامر', onPressed: _showQuickPanel, icon: const Icon(Icons.dashboard_customize_rounded)),
            ],
          ),
          floatingActionButton: _floatingQuickPanel ? FloatingActionButton.small(
            heroTag: 'v74_quick_panel_fab',
            backgroundColor: _accentColor,
            onPressed: _showQuickPanel,
            child: const Icon(Icons.bolt_rounded, color: Colors.white),
          ) : null,
          body: _loading ? const Center(child: CircularProgressIndicator()) : CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: LinearGradient(
                      begin: Alignment.topRight, end: Alignment.bottomLeft,
                      colors: [_accentColor.withValues(alpha: .42), const Color(0xFF1D3150), _v74Panel],
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: .09)),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('كل عالمك بمكان واحد', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text('الدردشة • السينما • الألعاب • الإبداع • المجتمع', style: TextStyle(color: Colors.white.withValues(alpha: .76))),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _search,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'ابحث عن قسم أو وظيفة...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _search.text.isEmpty ? null : IconButton(onPressed: _search.clear, icon: const Icon(Icons.close)),
                        filled: true, fillColor: Colors.black.withValues(alpha: .2),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _metric('الأقسام', _tools.length.toString(), Icons.apps_rounded),
                      _metric('المفضلة', _favorites.length.toString(), Icons.favorite_rounded),
                      _metric('آخر نشاط', _recent.isEmpty ? '—' : 'محدّث', Icons.history_rounded),
                    ]),
                  ]),
                ),
              )),
              if (favorites.isNotEmpty) SliverToBoxAdapter(child: _sectionTitle('المفضلة السريعة', Icons.favorite_rounded)),
              if (favorites.isNotEmpty) SliverToBoxAdapter(child: SizedBox(
                height: 92,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: favorites.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 9),
                  itemBuilder: (_, i) => _favoriteChip(favorites[i]),
                ),
              )),
              if (recentTools.isNotEmpty) SliverToBoxAdapter(child: _sectionTitle('تابع من حيث وصلت', Icons.history_rounded)),
              if (recentTools.isNotEmpty) SliverToBoxAdapter(child: SizedBox(
                height: 92,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  scrollDirection: Axis.horizontal,
                  itemCount: recentTools.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 9),
                  itemBuilder: (_, i) => _favoriteChip(recentTools[i]),
                ),
              )),
              SliverToBoxAdapter(child: SizedBox(height: 58, child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => ChoiceChip(
                  label: Text(_categories[i]),
                  selected: _category == _categories[i],
                  selectedColor: _accentColor.withValues(alpha: .3),
                  onSelected: (_) => setState(() => _category = _categories[i]),
                ),
              ))),
              if (tools.isEmpty) const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('ماكو نتائج مطابقة للبحث', style: TextStyle(color: Colors.white70))),
              ) else SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: MediaQuery.sizeOf(context).width > 650 ? 3 : 2,
                    mainAxisSpacing: 11, crossAxisSpacing: 11,
                    childAspectRatio: _compact ? 1.42 : 1.18,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _toolCard(tools[index]),
                    childCount: tools.length,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .08), borderRadius: BorderRadius.circular(13)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 15, color: _v74Cyan),
      const SizedBox(width: 5),
      Text('$label: $value', style: const TextStyle(color: Colors.white, fontSize: 12)),
    ]),
  );

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.fromLTRB(17, 12, 17, 9),
    child: Row(children: [
      Icon(icon, color: _accentColor, size: 19),
      const SizedBox(width: 8),
      Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
    ]),
  );

  Widget _favoriteChip(_V74Tool tool) => InkWell(
    onTap: () => _open(tool),
    borderRadius: BorderRadius.circular(17),
    child: Container(
      width: 170,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _v74Panel, borderRadius: BorderRadius.circular(17), border: Border.all(color: tool.color.withValues(alpha: .3))),
      child: Row(children: [
        Icon(tool.icon, color: tool.color, size: 26),
        const SizedBox(width: 9),
        Expanded(child: Text(tool.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
      ]),
    ),
  );

  Widget _toolCard(_V74Tool tool) => InkWell(
    onTap: () => _open(tool),
    borderRadius: BorderRadius.circular(21),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _v74Panel,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: tool.color.withValues(alpha: .24)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(
            color: tool.color.withValues(alpha: .14), borderRadius: BorderRadius.circular(14)),
            child: Icon(tool.icon, color: tool.color)),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _favorites.contains(tool.title) ? 'إزالة من المفضلة' : 'إضافة للمفضلة',
            onPressed: () => _toggleFavorite(tool),
            icon: Icon(_favorites.contains(tool.title) ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: _favorites.contains(tool.title) ? Colors.pinkAccent : Colors.white54, size: 19),
          ),
        ]),
        const Spacer(),
        Text(tool.title, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 4),
        Text(tool.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 11, height: 1.25)),
      ]),
    ),
  );
}
