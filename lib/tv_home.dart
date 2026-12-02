import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'advanced_features.dart';
import 'enhanced_public_chat.dart';
import 'game_center.dart';
import 'match_center.dart';
import 'cinema_v68.dart';

/// A separate TV-first destination: large landscape tiles, D-pad focus and
/// direct access to the existing authenticated community services.
class LoveVerseTvHomePage extends StatelessWidget {
  const LoveVerseTvHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <_TvDestination>[
      _TvDestination('الدردشة', 'تواصل مع الأصدقاء والرسائل', Icons.forum_rounded,
          const Color(0xFF6757D9), const EnhancedPublicChatPage()),
      _TvDestination('الألعاب', 'ألعاب وتحديات كرة القدم', Icons.sports_esports_rounded,
          const Color(0xFF168C91), const GameCenterPage()),
      _TvDestination('نتائج المباريات', 'مركز النتائج ومتابعة اللقاءات', Icons.sports_soccer_rounded,
          const Color(0xFF2375C9), const MatchCenterPage()),
      _TvDestination('سينما الملتقى', 'أفلام ومسلسلات وأنمي وغرف مشاهدة', Icons.movie_creation_rounded,
          const Color(0xFFB34F87), const CinemaV68Page()),
      _TvDestination('الرسائل الخاصة', 'محادثاتك الخاصة', Icons.mail_rounded,
          const Color(0xFFB27B32), const DirectMessagesPage()),
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF080B18),
        body: SafeArea(
          child: FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded, color: Color(0xFFB9AEFF), size: 38),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('LoveVerse TV', style: TextStyle(
                              color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                            Text('نسخة التلفزيون • عالمك على الشاشة الكبيرة',
                              style: TextStyle(color: Colors.white60, fontSize: 15)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'تسجيل الخروج',
                        autofocus: false,
                        icon: const Icon(Icons.logout_rounded, color: Colors.white70, size: 28),
                        onPressed: () => FirebaseAuth.instance.signOut(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  const Text('اختَر وجهتك', style: TextStyle(
                    color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 18),
                  Expanded(
                    child: GridView.builder(
                      itemCount: items.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3, crossAxisSpacing: 20, mainAxisSpacing: 20,
                        childAspectRatio: 1.65,
                      ),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _TvTile(item: item, autofocus: index == 0);
                      },
                    ),
                  ),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('استخدم أسهم الريموت للتنقل وزر OK للفتح',
                      style: TextStyle(color: Colors.white38, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TvDestination {
  const _TvDestination(this.title, this.subtitle, this.icon, this.color, this.page);
  final String title, subtitle;
  final IconData icon;
  final Color color;
  final Widget page;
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
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topRight, end: Alignment.bottomLeft,
            colors: [item.color.withValues(alpha: .95), item.color.withValues(alpha: .42)],
          ),
          border: Border.all(
            color: focused ? Colors.white : Colors.white.withValues(alpha: .16),
            width: focused ? 3 : 1,
          ),
          boxShadow: focused ? [BoxShadow(
            color: item.color.withValues(alpha: .45), blurRadius: 24, spreadRadius: 2)] : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            canRequestFocus: true,
            autofocus: autofocus,
            borderRadius: BorderRadius.circular(22),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => item.page)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(item.icon, color: Colors.white, size: 42),
                  const SizedBox(height: 14),
                  Text(item.title, style: const TextStyle(
                    color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Text(item.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white.withValues(alpha: .82), fontSize: 13)),
                ],
              ),
            ),
          ),
        ),
      );
    }),
  );
}
