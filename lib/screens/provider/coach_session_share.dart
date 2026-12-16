import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/models/coaching_model.dart';
import '../../core/services/highlight_card_service.dart';
import '../../widgets/folio/fo_practice_share.dart';
import '../../widgets/folio/fo_share_card.dart';
import '../../widgets/folio/folio.dart';
import '../onboarding/ob_style.dart';
import 'coach_kit.dart';
import 'coach_share.dart';

/// The photo behind a session's card: the green for putting, the wedge by
/// the hole for short game, a lesson on the range for the rest.
String sessionBanner(CoachingSession s) {
  final c = '${s.locationArea} ${s.name}'.toLowerCase();
  if (c.contains('putt')) return 'assets/images/club-news-greens.webp';
  if (c.contains('short') || c.contains('chip') || c.contains('bunker') || c.contains('pitch')) return 'assets/images/coach-session-banner.webp';
  return 'assets/images/coach-sessions-banner.webp';
}

String _level(CoachingSession s) {
  final l = s.targetSkillLevel.trim();
  return l.isEmpty || l.toLowerCase() == 'all' ? 'All levels' : l;
}

/// Shows a session as a story card in a sheet, ready to share to socials.
Future<void> shareSession(BuildContext context, WidgetRef ref, CoachingSession s) async {
  final coach = await loadCoachShareInfo(ref);
  if (!context.mounted) return;
  final banner = sessionBanner(s);
  final left = (s.maxPlayers - s.enrollmentCount).clamp(0, s.maxPlayers);
  final when = sessionDays(s);
  final starts = DateTime.now().isBefore(s.startDate) ? DateFormat('d MMM').format(s.startDate) : null;

  final text = [
    'Join my ${sessionKind(s).toLowerCase()} session "${s.name}"${s.location.isEmpty ? '' : ' at ${s.location}'}.',
    if (s.description?.trim().isNotEmpty ?? false) s.description!.trim(),
    [if (when.isNotEmpty) when, '${s.durationMinutes} min', if (s.weeks > 0) '${s.weeks} ${s.weeks == 1 ? 'week' : 'weeks'}${starts == null ? '' : ' from $starts'}'].join(' · '),
    ['${kes(s.pricePerSession)} a session', if (s.status != 'cancelled') left > 0 ? '$left ${left == 1 ? 'place' : 'places'} left' : 'Full right now'].join(' · '),
    'Book it on ScoreCaddie.',
  ].join('\n\n');

  await showPracticeShare(
    context,
    card: SessionShareCard(session: s, banner: banner, coach: coach),
    service: ref.read(highlightCardServiceProvider),
    title: 'Share this session',
    subtitle: 'A story-sized picture for Instagram, WhatsApp or TikTok',
    text: text,
    avatarUrl: coach.avatarUrl,
    banner: banner,
    clubName: s.location,
  );
}

/// A session as a story image: the session on its photo, then the price,
/// places and length, where it's on, and an ask to book.
class SessionShareCard extends StatelessWidget {
  const SessionShareCard({super.key, required this.session, required this.banner, required this.coach, this.now});

  final CoachingSession session;
  final String banner;
  final CoachShareInfo coach;

  /// Today, for "from 9 Jan"; set in tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final tone = sessionTone(s);
    final white = Fo.onPhotoA(.92);
    final when = [sessionDays(s), if (s.durationMinutes > 0) '${s.durationMinutes} min'].where((e) => e.isNotEmpty).join(' · ');
    final about = s.description?.trim() ?? '';

    return FoShareCard(
      banner: banner,
      name: coach.name,
      role: coach.role,
      avatarUrl: coach.avatarUrl,
      photoHeight: 400,
      fillBody: true,
      scrim: true,
      hero: Padding(
        padding: const EdgeInsets.fromLTRB(4, 96, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoachShareChip(tone: tone, icon: sessionIcon(s), label: sessionKind(s) == 'Group' ? 'Group session' : sessionKind(s)),
            const SizedBox(height: 10),
            Text(
              s.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Fo.t(38, weight: FontWeight.w700, color: Fo.onPhoto, height: 42 / 38, spacing: -1, shadows: Fo.photoShadow),
            ),
            if (about.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                about,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(15, color: white, height: 20 / 15, shadows: Fo.photoShadow),
              ),
            ],
            if (when.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                when,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Fo.t(15, weight: FontWeight.w600, color: Fo.onPhoto, height: 20 / 15, shadows: Fo.photoShadow),
              ),
            ],
          ],
        ),
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          const top = 16.0, bottom = 12.0, details = 186.0;
          final room = c.maxHeight - top - details - bottom;
          final full = s.maxPlayers - s.enrollmentCount <= 0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (c.maxHeight >= top + details) ...[const SizedBox(height: top), _details(tone)],
              const Spacer(),
              if (room >= CoachAskCard.height + 12 && s.status != 'cancelled') ...[
                CoachAskCard(
                  tone: tone,
                  title: full ? 'Full right now' : 'Want a place?',
                  line: full ? (coach.firstName == null ? 'Book a lesson on ScoreCaddie' : 'Book a lesson with ${coach.firstName} on ScoreCaddie') : 'Book it on ScoreCaddie',
                ),
                const SizedBox(height: bottom),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Price, places and length, then the club and who it's for.
  Widget _details(FoTone tone) {
    final s = session;
    final left = (s.maxPlayers - s.enrollmentCount).clamp(0, s.maxPlayers);
    final today = now ?? DateTime.now();
    final starts = today.isBefore(s.startDate) ? 'From ${DateFormat('d MMM').format(s.startDate)}' : 'Running now';
    final cancelled = s.status == 'cancelled';

    Widget stat(String label, String value, String note, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            style: Fo.t(13, weight: FontWeight.w600, color: color, height: 18 / 13),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Fo.t(22, weight: FontWeight.w700, height: 28 / 22, spacing: -.3),
          ),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Fo.t(13, color: Fo.sec, height: 18 / 13),
          ),
        ],
      ),
    );

    final area = sessionArea(s);
    return Container(
      height: 186,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: Ob.cardFill, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat('Price', kes(s.pricePerSession).replaceFirst('KES ', ''), 'KES a session', Fo.green),
              stat('Places', cancelled ? '—' : (left > 0 ? '$left left' : 'Full'), 'Of ${s.maxPlayers}', Fo.blue),
              stat('Length', s.weeks > 0 ? '${s.weeks} ${s.weeks == 1 ? 'week' : 'weeks'}' : '${s.durationMinutes} min', cancelled ? 'Cancelled' : starts, Fo.orange),
            ],
          ),
          const Spacer(),
          Divider(height: 1, thickness: 1, color: Fo.sep),
          const Spacer(),
          Row(
            children: [
              if (s.location.isNotEmpty) FoCrest(s.location, size: 40, radius: 10) else FoTile(tone, LucideIcons.mapPin, size: 40, radius: 10, iconSize: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.location.isEmpty ? area : s.location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Fo.t(17, weight: FontWeight.w600, height: 22 / 17),
                    ),
                    Text(
                      [if (s.location.isNotEmpty && area != s.location) area, _level(s)].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Fo.t(15, color: Fo.sec, height: 20 / 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
