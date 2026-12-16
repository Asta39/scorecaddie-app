import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../widgets/folio/fo_page.dart';
import '../../widgets/folio/folio.dart';
import '../../widgets/top_notification.dart';
import '../onboarding/ob_style.dart';

/// Answers to common questions for the signed-in role, and a way to reach
/// the team.
class HelpScreen extends StatefulWidget {
  final String? role;
  const HelpScreen({super.key, this.role});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  int _open = -1;

  static const _player = [
    (LucideIcons.chartNoAxesColumnDecreasing, FoTone.green, 'How is my handicap index worked out?',
        'It’s the average of your best 8 score differentials from your last 20 rounds, under the World Handicap System. Each differential compares your score with the course rating and slope of the tees you played.'),
    (LucideIcons.penLine, FoTone.orange, 'Why does my round need a marker?',
        'For a round to count towards your index, another golfer has to sign your card. Pick them in round setup and they sign when you finish.'),
    (LucideIcons.scanLine, FoTone.pink, 'Can I scan a paper card?',
        'Yes. On Play, choose Scan a paper card. ScoreCaddie reads every hole and fills in the round for you to check.'),
    (LucideIcons.userPlus, FoTone.teal, 'How do I add friends?',
        'Open Friends from You. Add someone with their friend code or by scanning their QR code, and share your own code from the QR button on You.'),
    (LucideIcons.users, FoTone.indigo, 'How do I book a caddie or coach?',
        'Open Club, then Caddies and coaches. Pick someone to see their profile and call them. Coaches also list sessions you can join in the app.'),
    (LucideIcons.utensils, FoTone.orange, 'How do I book a table at the clubhouse?',
        'Open Club, then Restaurant. Pick a day and time, choose your table on the plan, and book.'),
  ];

  static const _coach = [
    (LucideIcons.search, FoTone.teal, 'How do players find me?',
        'Players find you under Club, then Caddies and coaches. Keep Taking bookings on, and fill in your bio and specialities so they know what you teach.'),
    (LucideIcons.wallet, FoTone.green, 'How do payments work?',
        'Players pay you directly by M-Pesa, cash or bank. Record each payment on the Money tab so you both know who owes what.'),
    (LucideIcons.dumbbell, FoTone.violet, 'Can I send drills to players?',
        'Yes. Build a drill on the Drills tab, then open a student and tap Assign drill.'),
  ];

  static const _caddie = [
    (LucideIcons.circleCheck, FoTone.green, 'How do I show I’m available?',
        'Your availability decides whether players see you under Caddies and coaches. Switch it on when you’re ready for bookings.'),
    (LucideIcons.star, FoTone.orange, 'How do reviews work?',
        'Players can rate you after a round. Their reviews show on your profile.'),
    (LucideIcons.banknote, FoTone.blue, 'Who sets my fee?',
        'Caddie fees are set by your home club. Change your home club in Settings if you move.'),
  ];

  Future<void> _chat() async {
    final url = Uri.parse('https://wa.me/254115706542');
    final ok = await canLaunchUrl(url) && await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok && mounted) TopNotification.showError(context, 'WhatsApp isn’t available on this phone.');
  }

  @override
  Widget build(BuildContext context) {
    final faqs = switch (widget.role) { 'coach' => _coach, 'caddie' => _caddie, _ => _player };

    return FoPage(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text('Help', style: Fo.t(34, weight: FontWeight.w700, height: 41 / 34, spacing: -0.4))),
            const SizedBox(height: 4),
            Text('Most answers are here. If not, our team is a message away.', style: Fo.t(15, color: Fo.sec, height: 20 / 15)),
          ]),
        ),
        const SizedBox(height: 22),
        FoSection(
          title: 'Common questions',
          tone: FoTone.blue,
          icon: LucideIcons.circleHelp,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: ColoredBox(
              color: Ob.cardFill,
              child: Column(children: [
                for (final (i, f) in faqs.indexed) _question(i, f, last: i == faqs.length - 1),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 28),
        FoSection(
          title: 'Still need a hand?',
          tone: FoTone.green,
          icon: LucideIcons.messageCircle,
          child: FoList([
            FoRow('Chat with us on WhatsApp', tone: FoTone.green, icon: LucideIcons.messageCircle, subtitle: 'Opens WhatsApp with the ScoreCaddie team', onTap: _chat),
          ]),
        ),
      ],
    );
  }

  Widget _question(int i, (IconData, FoTone, String, String) f, {required bool last}) {
    final open = _open == i;
    return Padding(
      padding: const EdgeInsets.only(left: 16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 11), child: FoTile(f.$2, f.$1, size: 30, iconSize: 17)),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: Fo.sep))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(
                button: true,
                expanded: open,
                label: f.$3,
                excludeSemantics: true,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _open = open ? -1 : i);
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 14, 16, 14),
                      child: Row(children: [
                        Expanded(child: Text(f.$3, style: Fo.t(17, weight: open ? FontWeight.w600 : FontWeight.w400, height: 22 / 17))),
                        const SizedBox(width: 8),
                        AnimatedRotation(
                          turns: open ? .25 : 0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          child: Icon(LucideIcons.chevronRight, size: 18, color: Fo.chev),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: open
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(0, 0, 16, 16),
                        child: Text(f.$4, style: Fo.t(15, color: Fo.sec, height: 21 / 15)),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
