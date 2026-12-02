import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'game_center.dart';
import 'match_center.dart';
import 'cinema_v68.dart';

const _bg = Color(0xFF080817);
const _purple = Color(0xFF7828F4);
const _violet = Color(0xFFB58AFF);

class LoveVerseTvHomePage extends StatelessWidget {
  const LoveVerseTvHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cinema = const CinemaV68Page(tvMode: true);
    final destinations = <_TvDestination>[
      _TvDestination('سينما الملتقى', 'أفلام ومسلسلات وأنمي', Icons.movie_creation_rounded,
          const Color(0xFF9B35F5), cinema),
      _TvDestination('مركز الألعاب', 'ألعاب وتحديات متنوعة', Icons.sports_esports_rounded,
          const Color(0xFF8136D9), const GameCenterPage()),
      _TvDestination('نتائج المباريات', 'آخر النتائج ومتابعة اللقاءات', Icons.emoji_events_rounded,
          const Color(0xFFE9A51A), const MatchCenterPage()),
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
                    color: Color(0xFF0D0B20),
                    border: Border(left: BorderSide(color: Color(0x332F2360))),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 24, 14, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.play_circle_fill_rounded, color: _violet, size: 52),
                      const SizedBox(height: 5),
                      const Text('LoveVerse TV', textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                      const Text('WATCH • PLAY • ENJOY', textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 9, letterSpacing: 1.2)),
                      const SizedBox(height: 34),
                      _SideItem(icon: Icons.home_rounded, title: 'الرئيسية', selected: true, onTap: () {}),
                      _SideItem(icon: Icons.movie_filter_rounded, title: 'سينما العالم',
                        onTap: () => _open(context, cinema)),
                      _SideItem(icon: Icons.sports_esports_rounded, title: 'الألعاب',
                        onTap: () => _open(context, const GameCenterPage())),
                      _SideItem(icon: Icons.emoji_events_rounded, title: 'نتائج المباريات',
                        onTap: () => _open(context, const MatchCenterPage())),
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
                          const Expanded(child: Text('عالمك الترفيهي على الشاشة الكبيرة',
                            style: TextStyle(color: Colors.white70, fontSize: 17, fontWeight: FontWeight.w600))),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
                            decoration: BoxDecoration(border: Border.all(color: _violet), borderRadius: BorderRadius.circular(12)),
                            child: const Text('LOVEVERSE', style: TextStyle(color: _violet, fontWeight: FontWeight.w900)),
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
                                    colors: [Color(0xFF382064), Color(0xFF17142D), Color(0xFF101B35)],
                                  ),
                                  border: Border.all(color: const Color(0x557B42D8)),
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
                                    colors: [Color(0xFF143B58), Color(0xFF17152E), Color(0xFF301747)],
                                  ),
                                  border: Border.all(color: const Color(0x554B9AC5)),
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
                        const Text('أقسام LoveVerse TV', style: TextStyle(color: Colors.white,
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
  const _SideItem({required this.icon, required this.title, required this.onTap, this.selected = false});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Focus(
      child: Builder(builder: (context) {
        final focused = Focus.of(context).hasFocus;
        return Material(
          color: selected || focused ? _purple : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            autofocus: selected,
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              child: Row(children: [
                Icon(icon, color: Colors.white, size: 23),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: const TextStyle(color: Colors.white,
                  fontSize: 14, fontWeight: FontWeight.w700))),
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
    child: Builder(builder: (context) {
      final focused = Focus.of(context).hasFocus;
      return Material(
        color: _purple,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          autofocus: true,
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
              const SizedBox(width: 8),
              Icon(icon, color: Colors.white, size: 22),
              if (focused) const SizedBox(width: 4),
            ]),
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
  Widget build(BuildContext context) => Focus(
    autofocus: autofocus,
    child: Builder(builder: (context) {
      final focused = Focus.of(context).hasFocus;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft,
            colors: [item.color.withValues(alpha: .95), item.color.withValues(alpha: .28)]),
          border: Border.all(color: focused ? Colors.white : item.color.withValues(alpha: .65),
            width: focused ? 3 : 1),
          boxShadow: focused ? [BoxShadow(color: item.color.withValues(alpha: .38), blurRadius: 24)] : const [],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            autofocus: autofocus,
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => item.page)),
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
      );
    }),
  );
}
