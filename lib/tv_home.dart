import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'tv_football_center.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'tv_developer_center.dart';
import 'game_center.dart';
import 'match_center.dart';
import 'cinema_v68.dart';
import 'iptv_center.dart';
import 'tv_diagnostics.dart';
import 'repository_hub.dart';

const _bg = Color(0xFF070611);
const _purple = Color(0xFF783BFA);
const _violet = Color(0xFFC5A2FF);
const _gold = Color(0xFFE8C477);
const _tvName = 'عالم الأفلام والرياضة';

bool _isTvActivateKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.gameButtonA ||
    key == LogicalKeyboardKey.space;

class LoveVerseTvHomePage extends StatelessWidget {
  const LoveVerseTvHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = const CinemaV68Page(tvMode: true);
    final destinations = <_TvDestination>[
      _TvDestination('عالم الأفلام', 'أفلام ومسلسلات وأنمي', Icons.movie_creation_rounded,
          const Color(0xFF9B35F5), cinema),
      _TvDestination('مركز الألعاب', 'ألعاب وتحديات متنوعة', Icons.sports_esports_rounded,
          const Color(0xFF8136D9), const GameCenterPage()),
      _TvDestination('مستودعات الأفلام', 'مصادر أفلامك وتشغيل مباشر بدون مزامنة', Icons.video_library_rounded,
          const Color(0xFF6842A8), const RepositoryHubPage(tvMode: true)),
      _TvDestination('عالم كرة القدم', 'مصادر رسمية ونتائج ومصادرك الخاصة', Icons.sports_soccer_rounded,
          const Color(0xFF16834A), const TvFootballCenterPage()),
      _TvDestination('التلفزيون و IPTV', 'قنواتك وقوائم M3U وM3U8', Icons.live_tv_rounded,
          const Color(0xFF176080), const IptvCenterPage(tvMode: true)),
      _TvDestination('تشخيص التلفزيون', 'فحص الإنترنت وFirestore والحفظ', Icons.health_and_safety_rounded,
          const Color(0xFF287A69), const TvDiagnosticsPage()),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _bg,
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: 205,
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF0D0A1B),
                    border: Border(left: BorderSide(color: Color(0x557D55B8))),
                    boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(8, 0))],
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 24, 14, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.play_circle_fill_rounded, color: _violet, size: 52),
                      const SizedBox(height: 5),
                      const Text('عالم الأفلام والرياضة', textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                      const Text('WATCH • PLAY • ENJOY', textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 9, letterSpacing: 1.2)),
                      const SizedBox(height: 34),
                      _SideItem(icon: Icons.home_rounded, title: 'الرئيسية', selected: true, onTap: () {}, autofocus: false),
                      _SideItem(icon: Icons.movie_filter_rounded, title: 'سينما العالم',
                        onTap: () => _open(context, cinema)),
                      _SideItem(icon: Icons.sports_esports_rounded, title: 'الألعاب',
                        onTap: () => _open(context, const GameCenterPage())),
                      _SideItem(icon: Icons.video_library_rounded, title: 'مستودعات الأفلام',
                        onTap: () => _open(context, const RepositoryHubPage(tvMode: true))),
                      _SideItem(icon: Icons.sports_soccer_rounded, title: 'عالم كرة القدم',
                        onTap: () => _open(context, const TvFootballCenterPage())),
                      _SideItem(icon: Icons.live_tv_rounded, title: 'التلفزيون و IPTV',
                        onTap: () => _open(context, const IptvCenterPage(tvMode: true))),
                      _SideItem(icon: Icons.health_and_safety_rounded, title: 'تشخيص التلفزيون',
                        onTap: () => _open(context, const TvDiagnosticsPage())),
                      _SideItem(icon: Icons.campaign_rounded, title: 'المطور والتحديثات',
                        onTap: () => _open(context, const TvDeveloperCenterPage())),
                      const Spacer(),
                      _SideItem(icon: Icons.logout_rounded, title: 'تسجيل الخروج',
                        onTap: () => FirebaseAuth.instance.signOut()),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: FocusTraversalGroup(
                  policy: ReadingOrderTraversalPolicy(),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(28, 20, 30, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [
                          const Expanded(child: Text('أفلامك ورياضتك على الشاشة الكبيرة',
                            style: TextStyle(color: Colors.white70, fontSize: 17, fontWeight: FontWeight.w600))),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0x222C1B43),
                              border: Border.all(color: _gold.withValues(alpha: .8)),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: const [BoxShadow(color: Color(0x337D55B8), blurRadius: 16)],
                            ),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.auto_awesome, color: _gold, size: 15), SizedBox(width: 7),
                              Text('FILMS & SPORTS', style: TextStyle(color: _gold, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                            ]),
                          ),
                        ]),
                        const SizedBox(height: 16),
                        Expanded(
                          flex: 6,
                          child: Row(children: [
                            Expanded(
                              flex: 5,
                              child: Container(
                                padding: const EdgeInsets.all(28),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topRight, end: Alignment.bottomLeft,
                                    colors: [Color(0xFF51258B), Color(0xFF24163F), Color(0xFF101A32)],
                                  ),
                                  border: Border.all(color: const Color(0x88B58AFF), width: 1.4),
                                  boxShadow: const [BoxShadow(color: Color(0x447B42D8), blurRadius: 34, spreadRadius: 1)],
                                ),
                                child: Stack(children: [
                                  Positioned(left: 8, top: 5, child: Icon(Icons.movie_filter_rounded,
                                    size: 150, color: Colors.white.withValues(alpha: .045))),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Text('LOVEVERSE CINEMA', style: TextStyle(color: _violet,
                                        fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2)),
                                      const SizedBox(height: 12),
                                      const Text('ليلتك.. تبدأ هنا', style: TextStyle(color: Colors.white,
                                        fontSize: 34, fontWeight: FontWeight.w900)),
                                      const SizedBox(height: 10),
                                      const Text('أفلام • مسلسلات • أنمي', style: TextStyle(color: Colors.white70, fontSize: 18)),
                                      const SizedBox(height: 22),
                                      _GlowButton(label: 'افتح السينما الآن', icon: Icons.play_arrow_rounded,
                                        onTap: () => _open(context, cinema)),
                                    ],
                                  ),
                                ]),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 4,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                                    colors: [Color(0xFF176080), Color(0xFF17152E), Color(0xFF402052)],
                                  ),
                                  border: Border.all(color: const Color(0x776CCBE8), width: 1.3),
                                  boxShadow: const [BoxShadow(color: Color(0x333A9BCB), blurRadius: 28)],
                                ),
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.live_tv_rounded, color: Colors.white, size: 82),
                                    SizedBox(height: 18),
                                    Text('شاشة المشاهدة', style: TextStyle(color: Colors.white,
                                      fontSize: 25, fontWeight: FontWeight.w900)),
                                    SizedBox(height: 8),
                                    Text('تحكم بالريموت واستمتع', style: TextStyle(color: Colors.white60, fontSize: 15)),
                                  ],
                                ),
                              ),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 18),
                        const Text('أقسام عالم الأفلام والرياضة', style: TextStyle(color: Colors.white,
                          fontSize: 21, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 12),
                        Expanded(
                          flex: 4,
                          child: Row(
                            children: destinations.map((item) => Expanded(
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(end: 12),
                                child: _TvTile(item: item, autofocus: destinations.first == item),
                              ),
                            )).toList(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text('استخدم أسهم الريموت للتنقل واضغط OK للاختيار',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }
}

class _TvDestination {
  const _TvDestination(this.title, this.subtitle, this.icon, this.color, this.page);
  final String title, subtitle;
  final IconData icon;
  final Color color;
  final Widget page;
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.icon, required this.title, required this.onTap, this.selected = false, this.autofocus = false});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool selected, autofocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Focus(
      autofocus: autofocus,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && _isTvActivateKey(event.logicalKey)) {
          onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(builder: (context) {
        final focused = Focus.of(context).hasFocus;
        return Material(
          color: selected || focused ? _purple : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            canRequestFocus: false,
            focusColor: const Color(0x66C5A2FF),
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(children: [
                Icon(icon, color: Colors.white, size: 23),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: TextStyle(
                  color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700,
                  shadows: focused ? const [Shadow(color: _gold, blurRadius: 12)] : null,
                ))),
              ]),
            ),
          ),
        );
      }),
    ),
  );
}

class _GlowButton extends StatelessWidget {
  const _GlowButton({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent && _isTvActivateKey(event.logicalKey)) {
        onTap();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: Builder(builder: (context) {
      final focused = Focus.of(context).hasFocus;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: _purple,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: focused ? _gold : Colors.transparent, width: 2),
          boxShadow: focused ? const [BoxShadow(color: Color(0x88E8C477), blurRadius: 18)] : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(width: 8),
                Icon(icon, color: Colors.white, size: 22),
              ]),
            ),
          ),
        ),
      );
    }),
  );
}

class _TvTile extends StatelessWidget {
  const _TvTile({required this.item, required this.autofocus});
  final _TvDestination item;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    void open() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => item.page));
    return Focus(
      autofocus: autofocus,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && _isTvActivateKey(event.logicalKey)) {
          open();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(builder: (context) {
        final focused = Focus.of(context).hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
              colors: [item.color.withValues(alpha: .95), item.color.withValues(alpha: .28)]),
            border: Border.all(color: focused ? _gold : item.color.withValues(alpha: .72),
              width: focused ? 3 : 1.2),
            boxShadow: focused
              ? [BoxShadow(color: item.color.withValues(alpha: .48), blurRadius: 30, spreadRadius: 2),
                 const BoxShadow(color: Color(0x33E8C477), blurRadius: 12)]
              : const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 7))],
          ),
          child: Transform.scale(
            scale: focused ? 1.025 : 1,
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                canRequestFocus: false,
                borderRadius: BorderRadius.circular(20),
                onTap: open,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(item.icon, color: Colors.white, size: 43),
                      const SizedBox(height: 14),
                      Text(item.title, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      Text(item.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ]),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
